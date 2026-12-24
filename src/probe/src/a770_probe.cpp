#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#define VK_USE_PLATFORM_WIN32_KHR
#include <vulkan/vulkan.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <string>
#include <vector>

namespace fs = std::filesystem;

namespace {

static uint16_t float_to_fp16(float f) {
    uint32_t x;
    std::memcpy(&x, &f, 4);
    uint32_t sign = (x >> 16) & 0x8000u;
    int32_t exp = int32_t((x >> 23) & 0xffu) - 127 + 15;
    uint32_t mant = x & 0x7fffffu;
    if (exp <= 0) {
        if (exp < -10) return uint16_t(sign);
        mant |= 0x800000u;
        uint32_t shift = uint32_t(14 - exp);
        uint32_t half_m = (mant >> shift) + ((mant >> (shift - 1)) & 1u);
        return uint16_t(sign | half_m);
    }
    if (exp >= 31) return uint16_t(sign | 0x7c00u);
    uint32_t round_bit = (mant >> 12) & 1u;
    uint32_t res = sign | (uint32_t(exp) << 10) | (mant >> 13);
    if (round_bit && ((mant & 0xfffu) != 0 || (res & 1u))) ++res;
    return uint16_t(res);
}

static float fp16_to_float(uint16_t h) {
    uint32_t sign = uint32_t(h & 0x8000u) << 16;
    uint32_t exp = (h >> 10) & 0x1fu;
    uint32_t mant = h & 0x3ffu;
    uint32_t out;
    if (exp == 0) {
        if (mant == 0) {
            out = sign;
        } else {
            exp = 1;
            while ((mant & 0x400u) == 0) {
                mant <<= 1;
                --exp;
            }
            mant &= 0x3ffu;
            out = sign | ((exp + 127 - 15) << 23) | (mant << 13);
        }
    } else if (exp == 31) {
        out = sign | 0x7f800000u | (mant << 13);
    } else {
        out = sign | ((exp + 127 - 15) << 23) | (mant << 13);
    }
    float f;
    std::memcpy(&f, &out, 4);
    return f;
}

static float quant_fp16(float f) {
    return fp16_to_float(float_to_fp16(f));
}

static float nr_act_h_cpu(float x_in) {
    float x = quant_fp16(x_in);
    float t = std::clamp(x, -4.0f, 4.0f);
    float c0 = quant_fp16(-0.055908203125f);
    float c1 = quant_fp16(0.447265625f);
    float c2 = quant_fp16(0.89453125f);
    float u = quant_fp16(c0 * std::fabs(t) + c1);
    float v = quant_fp16(t * u + c2);
    return quant_fp16(x * v);
}

static std::vector<uint32_t> read_spv(const fs::path& p) {
    std::ifstream f(p, std::ios::binary | std::ios::ate);
    if (!f) throw std::runtime_error("Cannot open SPV: " + p.string());
    size_t sz = size_t(f.tellg());
    if (sz == 0 || (sz % 4) != 0) throw std::runtime_error("Invalid SPV size: " + p.string());
    std::vector<uint32_t> words(sz / 4);
    f.seekg(0);
    f.read(reinterpret_cast<char*>(words.data()), std::streamsize(sz));
    return words;
}

struct VkCtx {
    HMODULE loader = nullptr;
    PFN_vkGetInstanceProcAddr gipa = nullptr;
    VkInstance instance = VK_NULL_HANDLE;
    VkPhysicalDevice phy = VK_NULL_HANDLE;
    VkDevice device = VK_NULL_HANDLE;
    VkQueue queue = VK_NULL_HANDLE;
    uint32_t qfam = 0;
    VkCommandPool pool = VK_NULL_HANDLE;
    VkQueryPool qpool = VK_NULL_HANDLE;
    double timestamp_period_ns = 0.0;
    VkPhysicalDeviceMemoryProperties mem_props{};

    // Instance/Device functions
    PFN_vkCreateInstance vkCreateInstance = nullptr;
    PFN_vkDestroyInstance vkDestroyInstance = nullptr;
    PFN_vkEnumeratePhysicalDevices vkEnumeratePhysicalDevices = nullptr;
    PFN_vkGetPhysicalDeviceProperties2 vkGetPhysicalDeviceProperties2 = nullptr;
    PFN_vkGetPhysicalDeviceFeatures2 vkGetPhysicalDeviceFeatures2 = nullptr;
    PFN_vkGetPhysicalDeviceMemoryProperties vkGetPhysicalDeviceMemoryProperties = nullptr;
    PFN_vkGetPhysicalDeviceQueueFamilyProperties vkGetPhysicalDeviceQueueFamilyProperties = nullptr;
    PFN_vkEnumerateDeviceExtensionProperties vkEnumerateDeviceExtensionProperties = nullptr;
    PFN_vkGetPhysicalDeviceCooperativeMatrixPropertiesKHR vkGetPhysicalDeviceCooperativeMatrixPropertiesKHR = nullptr;
    PFN_vkCreateDevice vkCreateDevice = nullptr;
    PFN_vkDestroyDevice vkDestroyDevice = nullptr;
    PFN_vkGetDeviceProcAddr vkGetDeviceProcAddr = nullptr;
    PFN_vkGetDeviceQueue vkGetDeviceQueue = nullptr;

    PFN_vkCreateBuffer vkCreateBuffer = nullptr;
    PFN_vkDestroyBuffer vkDestroyBuffer = nullptr;
    PFN_vkGetBufferMemoryRequirements vkGetBufferMemoryRequirements = nullptr;
    PFN_vkAllocateMemory vkAllocateMemory = nullptr;
    PFN_vkFreeMemory vkFreeMemory = nullptr;
    PFN_vkBindBufferMemory vkBindBufferMemory = nullptr;
    PFN_vkMapMemory vkMapMemory = nullptr;
    PFN_vkUnmapMemory vkUnmapMemory = nullptr;
    PFN_vkCreateDescriptorSetLayout vkCreateDescriptorSetLayout = nullptr;
    PFN_vkDestroyDescriptorSetLayout vkDestroyDescriptorSetLayout = nullptr;
    PFN_vkCreateDescriptorPool vkCreateDescriptorPool = nullptr;
    PFN_vkDestroyDescriptorPool vkDestroyDescriptorPool = nullptr;
    PFN_vkAllocateDescriptorSets vkAllocateDescriptorSets = nullptr;
    PFN_vkUpdateDescriptorSets vkUpdateDescriptorSets = nullptr;
    PFN_vkCreatePipelineLayout vkCreatePipelineLayout = nullptr;
    PFN_vkDestroyPipelineLayout vkDestroyPipelineLayout = nullptr;
    PFN_vkCreateShaderModule vkCreateShaderModule = nullptr;
    PFN_vkDestroyShaderModule vkDestroyShaderModule = nullptr;
    PFN_vkCreateComputePipelines vkCreateComputePipelines = nullptr;
    PFN_vkDestroyPipeline vkDestroyPipeline = nullptr;
    PFN_vkCreateCommandPool vkCreateCommandPool = nullptr;
    PFN_vkDestroyCommandPool vkDestroyCommandPool = nullptr;
    PFN_vkAllocateCommandBuffers vkAllocateCommandBuffers = nullptr;
    PFN_vkFreeCommandBuffers vkFreeCommandBuffers = nullptr;
    PFN_vkBeginCommandBuffer vkBeginCommandBuffer = nullptr;
    PFN_vkEndCommandBuffer vkEndCommandBuffer = nullptr;
    PFN_vkCmdBindPipeline vkCmdBindPipeline = nullptr;
    PFN_vkCmdBindDescriptorSets vkCmdBindDescriptorSets = nullptr;
    PFN_vkCmdPushConstants vkCmdPushConstants = nullptr;
    PFN_vkCmdDispatch vkCmdDispatch = nullptr;
    PFN_vkCmdPipelineBarrier vkCmdPipelineBarrier = nullptr;
    PFN_vkCmdResetQueryPool vkCmdResetQueryPool = nullptr;
    PFN_vkCmdWriteTimestamp vkCmdWriteTimestamp = nullptr;
    PFN_vkCreateQueryPool vkCreateQueryPool = nullptr;
    PFN_vkDestroyQueryPool vkDestroyQueryPool = nullptr;
    PFN_vkGetQueryPoolResults vkGetQueryPoolResults = nullptr;
    PFN_vkCreateFence vkCreateFence = nullptr;
    PFN_vkDestroyFence vkDestroyFence = nullptr;
    PFN_vkWaitForFences vkWaitForFences = nullptr;
    PFN_vkQueueSubmit vkQueueSubmit = nullptr;

    void init() {
        loader = LoadLibraryA("vulkan-1.dll");
        if (!loader) throw std::runtime_error("vulkan-1.dll not found");
        gipa = reinterpret_cast<PFN_vkGetInstanceProcAddr>(GetProcAddress(loader, "vkGetInstanceProcAddr"));
        if (!gipa) throw std::runtime_error("vkGetInstanceProcAddr missing");

        vkCreateInstance = reinterpret_cast<PFN_vkCreateInstance>(gipa(nullptr, "vkCreateInstance"));
        VkApplicationInfo app{VK_STRUCTURE_TYPE_APPLICATION_INFO};
        app.pApplicationName = "a770_probe";
        app.apiVersion = VK_API_VERSION_1_3;
        VkInstanceCreateInfo ici{VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO};
        ici.pApplicationInfo = &app;
        if (vkCreateInstance(&ici, nullptr, &instance) != VK_SUCCESS)
            throw std::runtime_error("vkCreateInstance failed");

        #define LOAD_I(fn) fn = reinterpret_cast<PFN_##fn>(gipa(instance, #fn)); if (!fn) throw std::runtime_error("Missing " #fn);
        LOAD_I(vkDestroyInstance)
        LOAD_I(vkEnumeratePhysicalDevices)
        LOAD_I(vkGetPhysicalDeviceProperties2)
        LOAD_I(vkGetPhysicalDeviceFeatures2)
        LOAD_I(vkGetPhysicalDeviceMemoryProperties)
        LOAD_I(vkGetPhysicalDeviceQueueFamilyProperties)
        LOAD_I(vkEnumerateDeviceExtensionProperties)
        LOAD_I(vkGetPhysicalDeviceCooperativeMatrixPropertiesKHR)
        LOAD_I(vkCreateDevice)
        LOAD_I(vkDestroyDevice)
        LOAD_I(vkGetDeviceProcAddr)
        LOAD_I(vkGetDeviceQueue)
        #undef LOAD_I

        uint32_t count = 0;
        vkEnumeratePhysicalDevices(instance, &count, nullptr);
        std::vector<VkPhysicalDevice> pds(count);
        vkEnumeratePhysicalDevices(instance, &count, pds.data());

        for (auto pd : pds) {
            VkPhysicalDeviceSubgroupSizeControlProperties sscProps{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SUBGROUP_SIZE_CONTROL_PROPERTIES};
            VkPhysicalDeviceProperties2 p2{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2, &sscProps};
            vkGetPhysicalDeviceProperties2(pd, &p2);
            if (p2.properties.vendorID == 0x8086) {
                phy = pd;
                timestamp_period_ns = double(p2.properties.limits.timestampPeriod);
                std::cout << "GPU: " << p2.properties.deviceName
                          << " (vendor=0x" << std::hex << p2.properties.vendorID
                          << ", device=0x" << p2.properties.deviceID << std::dec << ")\n";
                std::cout << "  driverVersion=" << p2.properties.driverVersion
                          << ", maxComputeSharedMemorySize=" << p2.properties.limits.maxComputeSharedMemorySize
                          << ", minSubgroupSize=" << sscProps.minSubgroupSize
                          << ", maxSubgroupSize=" << sscProps.maxSubgroupSize
                          << ", timestampPeriod_ns=" << timestamp_period_ns << "\n";
                break;
            }
        }
        if (!phy) throw std::runtime_error("Intel GPU (0x8086) not found");

        vkGetPhysicalDeviceMemoryProperties(phy, &mem_props);

        uint32_t cmCount = 0;
        vkGetPhysicalDeviceCooperativeMatrixPropertiesKHR(phy, &cmCount, nullptr);
        std::vector<VkCooperativeMatrixPropertiesKHR> cmProps(cmCount, {VK_STRUCTURE_TYPE_COOPERATIVE_MATRIX_PROPERTIES_KHR});
        vkGetPhysicalDeviceCooperativeMatrixPropertiesKHR(phy, &cmCount, cmProps.data());
        std::cout << "  CooperativeMatrixProperties (" << cmCount << "):\n";
        for (uint32_t i = 0; i < cmCount; ++i) {
            const auto& c = cmProps[i];
            std::cout << "    [" << i << "] M=" << c.MSize << " N=" << c.NSize << " K=" << c.KSize
                      << " A=" << c.AType << " B=" << c.BType << " C=" << c.CType << " R=" << c.ResultType
                      << " scope=" << c.scope << "\n";
        }

        uint32_t qfc = 0;
        vkGetPhysicalDeviceQueueFamilyProperties(phy, &qfc, nullptr);
        std::vector<VkQueueFamilyProperties> qfps(qfc);
        vkGetPhysicalDeviceQueueFamilyProperties(phy, &qfc, qfps.data());
        while (qfam < qfc && !(qfps[qfam].queueFlags & VK_QUEUE_COMPUTE_BIT)) ++qfam;
        if (qfam == qfc) throw std::runtime_error("No compute queue family");

        VkPhysicalDeviceCooperativeMatrixFeaturesKHR cmf{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_COOPERATIVE_MATRIX_FEATURES_KHR};
        VkPhysicalDeviceShaderFloat16Int8Features f16f{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SHADER_FLOAT16_INT8_FEATURES};
        VkPhysicalDevice16BitStorageFeatures st16{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_16BIT_STORAGE_FEATURES};
        VkPhysicalDeviceSubgroupSizeControlFeatures ssc{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SUBGROUP_SIZE_CONTROL_FEATURES};
        VkPhysicalDeviceSynchronization2Features s2f{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SYNCHRONIZATION_2_FEATURES};
        VkPhysicalDeviceVulkanMemoryModelFeatures mmf{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_MEMORY_MODEL_FEATURES};
        VkPhysicalDeviceTimelineSemaphoreFeatures tf{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_TIMELINE_SEMAPHORE_FEATURES};
        VkPhysicalDeviceFeatures2 f2{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2};
        f2.pNext = &cmf; cmf.pNext = &f16f; f16f.pNext = &st16; st16.pNext = &ssc;
        ssc.pNext = &s2f; s2f.pNext = &mmf; mmf.pNext = &tf;
        vkGetPhysicalDeviceFeatures2(phy, &f2);

        if (!cmf.cooperativeMatrix || !f16f.shaderFloat16 || !st16.storageBuffer16BitAccess ||
            !ssc.subgroupSizeControl || !ssc.computeFullSubgroups || !s2f.synchronization2 ||
            !mmf.vulkanMemoryModel || !tf.timelineSemaphore) {
            throw std::runtime_error("Required Vulkan 1.3 / coopmat features not supported");
        }

        cmf.cooperativeMatrix = VK_TRUE;
        cmf.cooperativeMatrixRobustBufferAccess = VK_FALSE;
        f16f.shaderFloat16 = VK_TRUE; f16f.shaderInt8 = VK_FALSE;
        st16.storageBuffer16BitAccess = VK_TRUE;
        st16.uniformAndStorageBuffer16BitAccess = VK_FALSE;
        st16.storagePushConstant16 = VK_FALSE;
        st16.storageInputOutput16 = VK_FALSE;
        ssc.subgroupSizeControl = VK_TRUE;
        ssc.computeFullSubgroups = VK_TRUE;
        s2f.synchronization2 = VK_TRUE;
        mmf.vulkanMemoryModel = VK_TRUE;
        mmf.vulkanMemoryModelDeviceScope = VK_FALSE;
        mmf.vulkanMemoryModelAvailabilityVisibilityChains = VK_FALSE;
        tf.timelineSemaphore = VK_TRUE;

        float prio = 1.0f;
        VkDeviceQueueCreateInfo qci{VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO};
        qci.queueFamilyIndex = qfam;
        qci.queueCount = 1;
        qci.pQueuePriorities = &prio;

        const char* exts[] = {"VK_KHR_cooperative_matrix"};
        VkDeviceCreateInfo dci{VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO, &cmf};
        dci.queueCreateInfoCount = 1;
        dci.pQueueCreateInfos = &qci;
        dci.enabledExtensionCount = 1;
        dci.ppEnabledExtensionNames = exts;
        if (vkCreateDevice(phy, &dci, nullptr, &device) != VK_SUCCESS)
            throw std::runtime_error("vkCreateDevice failed");

        vkGetDeviceQueue(device, qfam, 0, &queue);

        #define LOAD_D(fn) fn = reinterpret_cast<PFN_##fn>(vkGetDeviceProcAddr(device, #fn)); if (!fn) throw std::runtime_error("Missing device fn " #fn);
        LOAD_D(vkCreateBuffer)
        LOAD_D(vkDestroyBuffer)
        LOAD_D(vkGetBufferMemoryRequirements)
        LOAD_D(vkAllocateMemory)
        LOAD_D(vkFreeMemory)
        LOAD_D(vkBindBufferMemory)
        LOAD_D(vkMapMemory)
        LOAD_D(vkUnmapMemory)
        LOAD_D(vkCreateDescriptorSetLayout)
        LOAD_D(vkDestroyDescriptorSetLayout)
        LOAD_D(vkCreateDescriptorPool)
        LOAD_D(vkDestroyDescriptorPool)
        LOAD_D(vkAllocateDescriptorSets)
        LOAD_D(vkUpdateDescriptorSets)
        LOAD_D(vkCreatePipelineLayout)
        LOAD_D(vkDestroyPipelineLayout)
        LOAD_D(vkCreateShaderModule)
        LOAD_D(vkDestroyShaderModule)
        LOAD_D(vkCreateComputePipelines)
        LOAD_D(vkDestroyPipeline)
        LOAD_D(vkCreateCommandPool)
        LOAD_D(vkDestroyCommandPool)
        LOAD_D(vkAllocateCommandBuffers)
        LOAD_D(vkFreeCommandBuffers)
        LOAD_D(vkBeginCommandBuffer)
        LOAD_D(vkEndCommandBuffer)
        LOAD_D(vkCmdBindPipeline)
        LOAD_D(vkCmdBindDescriptorSets)
        LOAD_D(vkCmdPushConstants)
        LOAD_D(vkCmdDispatch)
        LOAD_D(vkCmdPipelineBarrier)
        LOAD_D(vkCmdResetQueryPool)
        LOAD_D(vkCmdWriteTimestamp)
        LOAD_D(vkCreateQueryPool)
        LOAD_D(vkDestroyQueryPool)
        LOAD_D(vkGetQueryPoolResults)
        LOAD_D(vkCreateFence)
        LOAD_D(vkDestroyFence)
        LOAD_D(vkWaitForFences)
        LOAD_D(vkQueueSubmit)
        #undef LOAD_D

        VkCommandPoolCreateInfo cpci{VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO};
        cpci.flags = VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT;
        cpci.queueFamilyIndex = qfam;
        if (vkCreateCommandPool(device, &cpci, nullptr, &pool) != VK_SUCCESS)
            throw std::runtime_error("vkCreateCommandPool failed");

        VkQueryPoolCreateInfo qpci{VK_STRUCTURE_TYPE_QUERY_POOL_CREATE_INFO};
        qpci.queryType = VK_QUERY_TYPE_TIMESTAMP;
        qpci.queryCount = 2;
        if (vkCreateQueryPool(device, &qpci, nullptr, &qpool) != VK_SUCCESS)
            throw std::runtime_error("vkCreateQueryPool failed");
    }

    ~VkCtx() {
        if (device) {
            if (qpool) vkDestroyQueryPool(device, qpool, nullptr);
            if (pool) vkDestroyCommandPool(device, pool, nullptr);
            vkDestroyDevice(device, nullptr);
        }
        if (instance) vkDestroyInstance(instance, nullptr);
        if (loader) FreeLibrary(loader);
    }

    uint32_t find_mem_type(uint32_t bits, VkMemoryPropertyFlags want) const {
        for (uint32_t i = 0; i < mem_props.memoryTypeCount; ++i) {
            if ((bits & (1u << i)) && (mem_props.memoryTypes[i].propertyFlags & want) == want)
                return i;
        }
        throw std::runtime_error("No matching memory type");
    }
};

struct HostVisibleBuf {
    VkCtx* ctx = nullptr;
    VkBuffer buf = VK_NULL_HANDLE;
    VkDeviceMemory mem = VK_NULL_HANDLE;
    VkDeviceSize bytes = 0;

    HostVisibleBuf() = default;
    HostVisibleBuf(VkCtx* c, VkDeviceSize sz) : ctx(c), bytes(sz) {
        VkBufferCreateInfo bci{VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO};
        bci.size = sz;
        bci.usage = VK_BUFFER_USAGE_STORAGE_BUFFER_BIT;
        bci.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
        if (ctx->vkCreateBuffer(ctx->device, &bci, nullptr, &buf) != VK_SUCCESS)
            throw std::runtime_error("vkCreateBuffer failed");
        VkMemoryRequirements mr{};
        ctx->vkGetBufferMemoryRequirements(ctx->device, buf, &mr);
        VkMemoryAllocateInfo mai{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
        mai.allocationSize = mr.size;
        mai.memoryTypeIndex = ctx->find_mem_type(mr.memoryTypeBits,
            VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
        if (ctx->vkAllocateMemory(ctx->device, &mai, nullptr, &mem) != VK_SUCCESS)
            throw std::runtime_error("vkAllocateMemory failed");
        ctx->vkBindBufferMemory(ctx->device, buf, mem, 0);
    }
    ~HostVisibleBuf() {
        if (ctx && ctx->device) {
            if (buf) ctx->vkDestroyBuffer(ctx->device, buf, nullptr);
            if (mem) ctx->vkFreeMemory(ctx->device, mem, nullptr);
        }
    }
    HostVisibleBuf(const HostVisibleBuf&) = delete;
    HostVisibleBuf& operator=(const HostVisibleBuf&) = delete;

    void upload(const void* data, size_t sz) {
        void* p = nullptr;
        ctx->vkMapMemory(ctx->device, mem, 0, sz, 0, &p);
        std::memcpy(p, data, sz);
        ctx->vkUnmapMemory(ctx->device, mem);
    }
    void download(void* out, size_t sz) {
        void* p = nullptr;
        ctx->vkMapMemory(ctx->device, mem, 0, sz, 0, &p);
        std::memcpy(out, p, sz);
        ctx->vkUnmapMemory(ctx->device, mem);
    }
    void zero() {
        void* p = nullptr;
        ctx->vkMapMemory(ctx->device, mem, 0, bytes, 0, &p);
        std::memset(p, 0, size_t(bytes));
        ctx->vkUnmapMemory(ctx->device, mem);
    }
};

struct PipelineRun {
    bool pipeline_ok = false;
    VkResult create_rc = VK_SUCCESS;
    double elapsed_ms = 0.0;
};

static PipelineRun run_compute(
    VkCtx& ctx,
    const fs::path& spv_path,
    uint32_t required_sg, // 0 = omit RequiredSubgroupSize
    const std::vector<HostVisibleBuf*>& bufs,
    uint32_t gx, uint32_t gy, uint32_t gz,
    uint32_t warmup_iters,
    uint32_t measure_iters,
    const void* push_data = nullptr,
    uint32_t push_bytes = 0)
{
    PipelineRun res{};
    auto words = read_spv(spv_path);

    std::vector<VkDescriptorSetLayoutBinding> bindings(bufs.size());
    for (size_t i = 0; i < bufs.size(); ++i) {
        bindings[i] = {uint32_t(i), VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, 1, VK_SHADER_STAGE_COMPUTE_BIT, nullptr};
    }
    VkDescriptorSetLayoutCreateInfo dslci{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO};
    dslci.bindingCount = uint32_t(bindings.size());
    dslci.pBindings = bindings.data();
    VkDescriptorSetLayout dsl = VK_NULL_HANDLE;
    ctx.vkCreateDescriptorSetLayout(ctx.device, &dslci, nullptr, &dsl);

    VkPushConstantRange pcr{VK_SHADER_STAGE_COMPUTE_BIT, 0, push_bytes};
    VkPipelineLayoutCreateInfo plci{VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO};
    plci.setLayoutCount = 1;
    plci.pSetLayouts = &dsl;
    plci.pushConstantRangeCount = push_bytes ? 1u : 0u;
    plci.pPushConstantRanges = push_bytes ? &pcr : nullptr;
    VkPipelineLayout pl = VK_NULL_HANDLE;
    ctx.vkCreatePipelineLayout(ctx.device, &plci, nullptr, &pl);

    VkShaderModuleCreateInfo smci{VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO};
    smci.codeSize = words.size() * 4;
    smci.pCode = words.data();
    VkShaderModule mod = VK_NULL_HANDLE;
    ctx.vkCreateShaderModule(ctx.device, &smci, nullptr, &mod);

    VkPipelineShaderStageRequiredSubgroupSizeCreateInfo sg{VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_REQUIRED_SUBGROUP_SIZE_CREATE_INFO};
    sg.requiredSubgroupSize = required_sg;

    VkComputePipelineCreateInfo cpci{VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO};
    cpci.stage.sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
    cpci.stage.pNext = required_sg ? &sg : nullptr;
    cpci.stage.flags = required_sg ? VK_PIPELINE_SHADER_STAGE_CREATE_REQUIRE_FULL_SUBGROUPS_BIT : 0;
    cpci.stage.stage = VK_SHADER_STAGE_COMPUTE_BIT;
    cpci.stage.module = mod;
    cpci.stage.pName = "main";
    cpci.layout = pl;

    VkPipeline pipe = VK_NULL_HANDLE;
    res.create_rc = ctx.vkCreateComputePipelines(ctx.device, VK_NULL_HANDLE, 1, &cpci, nullptr, &pipe);
    ctx.vkDestroyShaderModule(ctx.device, mod, nullptr);
    if (res.create_rc != VK_SUCCESS || !pipe) {
        ctx.vkDestroyPipelineLayout(ctx.device, pl, nullptr);
        ctx.vkDestroyDescriptorSetLayout(ctx.device, dsl, nullptr);
        return res;
    }
    res.pipeline_ok = true;

    VkDescriptorPoolSize dps{VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, uint32_t(bufs.size())};
    VkDescriptorPoolCreateInfo dpci{VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO};
    dpci.maxSets = 1;
    dpci.poolSizeCount = 1;
    dpci.pPoolSizes = &dps;
    VkDescriptorPool dp = VK_NULL_HANDLE;
    ctx.vkCreateDescriptorPool(ctx.device, &dpci, nullptr, &dp);

    VkDescriptorSetAllocateInfo dsai{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO};
    dsai.descriptorPool = dp;
    dsai.descriptorSetCount = 1;
    dsai.pSetLayouts = &dsl;
    VkDescriptorSet ds = VK_NULL_HANDLE;
    ctx.vkAllocateDescriptorSets(ctx.device, &dsai, &ds);

    std::vector<VkDescriptorBufferInfo> dbis(bufs.size());
    std::vector<VkWriteDescriptorSet> writes(bufs.size());
    for (size_t i = 0; i < bufs.size(); ++i) {
        dbis[i] = {bufs[i]->buf, 0, VK_WHOLE_SIZE};
        writes[i] = {VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, nullptr, ds, uint32_t(i), 0, 1,
                     VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, nullptr, &dbis[i], nullptr};
    }
    ctx.vkUpdateDescriptorSets(ctx.device, uint32_t(writes.size()), writes.data(), 0, nullptr);

    VkCommandBufferAllocateInfo cbai{VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO};
    cbai.commandPool = ctx.pool;
    cbai.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY;
    cbai.commandBufferCount = 1;
    VkCommandBuffer cb = VK_NULL_HANDLE;
    ctx.vkAllocateCommandBuffers(ctx.device, &cbai, &cb);

    auto submit_batch = [&](uint32_t count, bool timed) {
        VkCommandBufferBeginInfo cbbi{VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
        cbbi.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
        ctx.vkBeginCommandBuffer(cb, &cbbi);
        if (timed) ctx.vkCmdResetQueryPool(cb, ctx.qpool, 0, 2);
        ctx.vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_COMPUTE, pipe);
        ctx.vkCmdBindDescriptorSets(cb, VK_PIPELINE_BIND_POINT_COMPUTE, pl, 0, 1, &ds, 0, nullptr);
        if (push_bytes && push_data) {
            ctx.vkCmdPushConstants(cb, pl, VK_SHADER_STAGE_COMPUTE_BIT, 0, push_bytes, push_data);
        }
        if (timed) ctx.vkCmdWriteTimestamp(cb, VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, ctx.qpool, 0);
        for (uint32_t i = 0; i < count; ++i) {
            ctx.vkCmdDispatch(cb, gx, gy, gz);
            if (i + 1 < count) {
                VkMemoryBarrier mb{VK_STRUCTURE_TYPE_MEMORY_BARRIER};
                mb.srcAccessMask = VK_ACCESS_SHADER_WRITE_BIT;
                mb.dstAccessMask = VK_ACCESS_SHADER_READ_BIT | VK_ACCESS_SHADER_WRITE_BIT;
                ctx.vkCmdPipelineBarrier(cb, VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,
                    VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT, 0, 1, &mb, 0, nullptr, 0, nullptr);
            }
        }
        if (timed) ctx.vkCmdWriteTimestamp(cb, VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT, ctx.qpool, 1);
        ctx.vkEndCommandBuffer(cb);

        VkFenceCreateInfo fci{VK_STRUCTURE_TYPE_FENCE_CREATE_INFO};
        VkFence fence = VK_NULL_HANDLE;
        ctx.vkCreateFence(ctx.device, &fci, nullptr, &fence);
        VkSubmitInfo si{VK_STRUCTURE_TYPE_SUBMIT_INFO};
        si.commandBufferCount = 1;
        si.pCommandBuffers = &cb;
        ctx.vkQueueSubmit(ctx.queue, 1, &si, fence);
        ctx.vkWaitForFences(ctx.device, 1, &fence, VK_TRUE, UINT64_MAX);
        ctx.vkDestroyFence(ctx.device, fence, nullptr);
    };

    if (warmup_iters > 0) submit_batch(warmup_iters, false);
    submit_batch(measure_iters, true);

    uint64_t ts[2]{};
    ctx.vkGetQueryPoolResults(ctx.device, ctx.qpool, 0, 2, sizeof(ts), ts, sizeof(uint64_t),
                              VK_QUERY_RESULT_64_BIT | VK_QUERY_RESULT_WAIT_BIT);
    res.elapsed_ms = double(ts[1] - ts[0]) * ctx.timestamp_period_ns / 1e6 / double(measure_iters);

    ctx.vkFreeCommandBuffers(ctx.device, ctx.pool, 1, &cb);
    ctx.vkDestroyDescriptorPool(ctx.device, dp, nullptr);
    ctx.vkDestroyPipeline(ctx.device, pipe, nullptr);
    ctx.vkDestroyPipelineLayout(ctx.device, pl, nullptr);
    ctx.vkDestroyDescriptorSetLayout(ctx.device, dsl, nullptr);
    return res;
}

static void compare_arrays(const std::vector<float>& got, const std::vector<float>& ref, double& max_err, double& rmse) {
    max_err = 0.0;
    double sq = 0.0;
    for (size_t i = 0; i < ref.size(); ++i) {
        if (!std::isfinite(got[i])) {
            max_err = 1e9;
            rmse = 1e9;
            return;
        }
        double e = std::fabs(double(got[i]) - double(ref[i]));
        max_err = std::max(max_err, e);
        sq += e * e;
    }
    rmse = std::sqrt(sq / double(ref.size()));
}

static void run_experiment1(VkCtx& ctx, const fs::path& shader_dir) {
    std::cout << "\n=== Experiment 1: A770 8x8x16 CoopMat + Shared Handoff + B580 Contrast ===\n";
    // Stage 1: A (8x32) * B1 (32x16) -> Out1 (8x16), then Stage 2: act(Out1) (8x16) * B2 (16x16) -> Out2 (8x16)
    std::vector<uint16_t> hA(8 * 32), hB1(32 * 16), hB2(16 * 16);
    std::vector<float> fA(8 * 32), fB1(32 * 16), fB2(16 * 16); // logical row-major for CPU ref

    auto gen = [](uint32_t idx) {
        return 0.1f * std::sin(0.37f * float(idx) + 0.5f) + 0.05f * std::cos(0.19f * float(idx));
    };

    for (uint32_t m = 0; m < 8; ++m) {
        for (uint32_t k = 0; k < 32; ++k) {
            uint16_t hv = float_to_fp16(gen(m * 32 + k));
            hA[m * 32 + k] = hv;
            fA[m * 32 + k] = fp16_to_float(hv);
        }
    }
    // B1 logical (K=32, N=16) packed as two 16x16 col-major tiles: [k_tile=0..1][16_n][16_k]
    for (uint32_t k = 0; k < 32; ++k) {
        for (uint32_t n = 0; n < 16; ++n) {
            uint16_t hv = float_to_fp16(gen(1000u + k * 16 + n));
            fB1[k * 16 + n] = fp16_to_float(hv);
            uint32_t kt = k / 16u;
            uint32_t kl = k % 16u;
            hB1[kt * 256u + n * 16u + kl] = hv;
        }
    }
    // B2 logical (K=16, N=16) packed as one 16x16 col-major tile: [16_n][16_k]
    for (uint32_t k = 0; k < 16; ++k) {
        for (uint32_t n = 0; n < 16; ++n) {
            uint16_t hv = float_to_fp16(gen(2000u + k * 16 + n));
            fB2[k * 16 + n] = fp16_to_float(hv);
            hB2[n * 16 + k] = hv;
        }
    }

    std::vector<float> ref1(8 * 16, 0.0f), ref2(8 * 16, 0.0f);
    std::vector<float> act1(8 * 16, 0.0f);
    for (uint32_t m = 0; m < 8; ++m) {
        for (uint32_t n = 0; n < 16; ++n) {
            float s = 0.0f;
            for (uint32_t k = 0; k < 32; ++k) s += fA[m * 32 + k] * fB1[k * 16 + n];
            ref1[m * 16 + n] = s;
            act1[m * 16 + n] = nr_act_h_cpu(s);
        }
    }
    for (uint32_t m = 0; m < 8; ++m) {
        for (uint32_t n = 0; n < 16; ++n) {
            float s = 0.0f;
            for (uint32_t k = 0; k < 16; ++k) s += act1[m * 16 + k] * fB2[k * 16 + n];
            ref2[m * 16 + n] = s;
        }
    }

    HostVisibleBuf dA(&ctx, hA.size() * 2);
    HostVisibleBuf dB1(&ctx, hB1.size() * 2);
    HostVisibleBuf dB2(&ctx, hB2.size() * 2);
    HostVisibleBuf dOut1(&ctx, 128 * 4);
    HostVisibleBuf dOut2(&ctx, 128 * 4);
    dA.upload(hA.data(), hA.size() * 2);
    dB1.upload(hB1.data(), hB1.size() * 2);
    dB2.upload(hB2.data(), hB2.size() * 2);

    std::vector<HostVisibleBuf*> bufs = {&dA, &dB1, &dB2, &dOut1, &dOut2};
    std::vector<uint32_t> passing_sgs;

    for (uint32_t sg : {8u, 16u, 32u}) {
        dOut1.zero();
        dOut2.zero();
        fs::path spv = shader_dir / ("gemm_a770_8x8x16_sg" + std::to_string(sg) + ".spv");
        auto run = run_compute(ctx, spv, sg, bufs, 1, 1, 1, 0, 1);
        std::vector<float> got1(128), got2(128);
        dOut1.download(got1.data(), 128 * 4);
        dOut2.download(got2.data(), 128 * 4);
        double e1 = 0, r1 = 0, e2 = 0, r2 = 0;
        compare_arrays(got1, ref1, e1, r1);
        compare_arrays(got2, ref2, e2, r2);
        bool ok = run.pipeline_ok && e1 <= 1e-4 && e2 <= 1e-3;
        if (ok) passing_sgs.push_back(sg);
        std::cout << "  A770 8x8x16 SG" << sg
                  << ": pipeline_ok=" << run.pipeline_ok << " (rc=" << run.create_rc << ")"
                  << ", stage1_max_err=" << e1 << ", stage1_rmse=" << r1
                  << ", stage2_max_err=" << e2 << ", stage2_rmse=" << r2
                  << " -> " << (ok ? "PASS" : "FAIL") << "\n";
    }

    // Contrast with B580 8x16x16 + MAT_H at SG32
    {
        dOut1.zero();
        dOut2.zero();
        fs::path spv = shader_dir / "gemm_b580_8x16x16.spv";
        auto run = run_compute(ctx, spv, 32, bufs, 1, 1, 1, 0, 1);
        std::vector<float> got1(128);
        dOut1.download(got1.data(), 128 * 4);
        double e1 = 0, r1 = 0;
        compare_arrays(got1, ref1, e1, r1);
        std::cout << "  B580 8x16x16 SG32: pipeline_ok=" << run.pipeline_ok << " (rc=" << run.create_rc << ")"
                  << ", stage1_max_err=" << e1 << ", stage1_rmse=" << r1
                  << " (expected silent mismatch on A770)\n";
    }

    std::cout << "\n=== Experiment 1b: 256x256x256 GEMM Throughput (XMX 8x8x16 vs Pure FP16 ALU) ===\n";
    const uint32_t M = 256, N = 256, K = 256;
    std::vector<uint16_t> bmA(M * K), bmB(N * K);
    std::vector<float> bfA(M * K), bfB(N * K), bmRef(M * N, 0.0f);
    for (uint32_t i = 0; i < M * K; ++i) {
        uint16_t hv = float_to_fp16(0.05f * std::sin(0.013f * float(i)));
        bmA[i] = hv;
        bfA[i] = fp16_to_float(hv);
    }
    for (uint32_t i = 0; i < N * K; ++i) {
        uint16_t hv = float_to_fp16(0.05f * std::cos(0.017f * float(i)));
        bmB[i] = hv;
        bfB[i] = fp16_to_float(hv);
    }
    for (uint32_t m = 0; m < M; ++m) {
        for (uint32_t n = 0; n < N; ++n) {
            float s = 0.0f;
            for (uint32_t k = 0; k < K; ++k) s += bfA[m * K + k] * bfB[n * K + k];
            bmRef[m * N + n] = s;
        }
    }

    HostVisibleBuf dmA(&ctx, bmA.size() * 2);
    HostVisibleBuf dmB(&ctx, bmB.size() * 2);
    HostVisibleBuf dmC(&ctx, bmRef.size() * 4);
    dmA.upload(bmA.data(), bmA.size() * 2);
    dmB.upload(bmB.data(), bmB.size() * 2);
    std::vector<HostVisibleBuf*> bbufs = {&dmA, &dmB, &dmC};

    const double flops = 2.0 * double(M) * double(N) * double(K);
    dmC.zero();
    auto alu_run = run_compute(ctx, shader_dir / "bench_alu_fp16.spv", 0, bbufs, M / 16, N / 16, 1, 50, 200);
    std::vector<float> gotC(M * N);
    dmC.download(gotC.data(), gotC.size() * 4);
    double alu_err = 0, alu_rmse = 0;
    compare_arrays(gotC, bmRef, alu_err, alu_rmse);
    double alu_tflops = (flops / (alu_run.elapsed_ms * 1e-3)) / 1e12;
    std::cout << "  ALU FP16->FP32 (16x16 WG): ms=" << alu_run.elapsed_ms
              << ", TFLOPS=" << alu_tflops << ", max_err=" << alu_err << ", rmse=" << alu_rmse << "\n";

    for (uint32_t sg : passing_sgs) {
        dmC.zero();
        fs::path spv = shader_dir / ("bench_a770_8x8x16_sg" + std::to_string(sg) + ".spv");
        auto xmx_run = run_compute(ctx, spv, sg, bbufs, M / 32, N / 16, 1, 50, 200);
        dmC.download(gotC.data(), gotC.size() * 4);
        double err = 0, rmse = 0;
        compare_arrays(gotC, bmRef, err, rmse);
        double tflops = (flops / (xmx_run.elapsed_ms * 1e-3)) / 1e12;
        double speedup = alu_run.elapsed_ms / xmx_run.elapsed_ms;
        std::cout << "  XMX 8x8x16 SG" << sg << ": ms=" << xmx_run.elapsed_ms
                  << ", TFLOPS=" << tflops << ", speedup=" << speedup << "x"
                  << ", max_err=" << err << ", rmse=" << rmse << "\n";
    }
}

static uint32_t io_at_cpu(uint32_t px, uint32_t py, uint32_t c, uint32_t W, uint32_t H, uint32_t C) {
    uint32_t t = ((py / 4u) * (W / 4u) + px / 4u) * 16u + 4u * (py % 4u) + (px % 4u);
    return ((t / 16u) * (C / 16u) + c / 16u) * 256u + (t % 16u) * 16u + (c % 16u);
}

static uint16_t fp16_add(uint16_t a, uint16_t b) {
    return float_to_fp16(fp16_to_float(a) + fp16_to_float(b));
}
static uint16_t fp16_mul(uint16_t a, uint16_t b) {
    return float_to_fp16(fp16_to_float(a) * fp16_to_float(b));
}

static uint16_t fp16_ulp_dist(uint16_t a, uint16_t b) {
    auto to_ord = [](uint16_t h) -> int32_t {
        if ((h & 0x7fffu) > 0x7c00u) return 0; // NaN
        if (h & 0x8000u) return -int32_t(h & 0x7fffu);
        return int32_t(h);
    };
    if (a == b) return 0;
    if ((a & 0x7fffu) == 0 && (b & 0x7fffu) == 0) return 0;
    return uint16_t(std::abs(to_ord(a) - to_ord(b)));
}

static void run_experiment2_f03(VkCtx& ctx, const fs::path& shader_dir) {
    std::cout << "\n=== Experiment 2: Real Small Kernel (f03-plain) with Actual Staged Weights ===\n";
    fs::path pkg_root(R"(C:\Users\Administrator\AppData\Local\IntelNR\UnifiedPackages\current-0427b86b94a10602-Enhanced\payload\nr-intel\small)");
    fs::path weight_path = pkg_root / "assets/cold/1dd6c0d4d3cff57d44310b9e5124aea004688c76b0f81b03a0debe7741780cfd__ioport_2_ioport_pack.fp16.bin";
    fs::path b580_spv = pkg_root / "assets/spv/818bc5e8ada32ec8b7ac781db663f2eb4bbd30392a7dabe0ed70f53a409237e3__small-next-f03-plain.spv";
    fs::path a770_spv = shader_dir / "f03_a770.spv";

    std::ifstream wf(weight_path, std::ios::binary | std::ios::ate);
    if (!wf) throw std::runtime_error("Cannot open staged weight file: " + weight_path.string());
    size_t wbytes = size_t(wf.tellg());
    std::vector<uint16_t> weights(wbytes / 2);
    wf.seekg(0);
    wf.read(reinterpret_cast<char*>(weights.data()), std::streamsize(wbytes));
    std::cout << "  Loaded real weight file: " << wbytes << " bytes (" << weights.size() << " halfs)\n";

    // From port_network_runtime.txt PASS 2 "r02_ioport_block2_0":
    // PUSH 672 384 336 192 32 64 16768 0 0 0 0 0 0 0 336 192 0...
    const uint32_t K = 32, N = 64, weight_half = 16768;

    auto run_case = [&](const char* label, uint32_t IW, uint32_t IH, bool verify_cpu, uint32_t warmup, uint32_t iters) {
        const uint32_t OW = IW / 2u;
        const uint32_t OH = IH / 2u;
        std::cout << "\n  --- Case: " << label << " (" << IW << "x" << IH << "x" << K
                  << " -> " << OW << "x" << OH << "x" << N << ") ---\n";

        std::vector<uint16_t> hIn(size_t(IW) * IH * K);
        for (size_t i = 0; i < hIn.size(); ++i) {
            hIn[i] = float_to_fp16(0.25f * std::sin(0.0113f * float(i % 4099) + 0.17f));
        }

        uint32_t pc[32]{};
        pc[0] = IW; pc[1] = IH; pc[2] = OW; pc[3] = OH;
        pc[4] = K;  pc[5] = N;  pc[6] = weight_half; pc[7] = 0;
        pc[8] = 0;  pc[9] = 0;  pc[10] = 0; pc[11] = 0;
        pc[12] = 0; pc[13] = 0; pc[14] = OW; pc[15] = OH;

        HostVisibleBuf bW(&ctx, weights.size() * 2);
        HostVisibleBuf bDummy(&ctx, 64);
        HostVisibleBuf bIn(&ctx, hIn.size() * 2);
        HostVisibleBuf bOut(&ctx, size_t(OW) * OH * N * 2);
        bW.upload(weights.data(), weights.size() * 2);
        bDummy.zero();
        bIn.upload(hIn.data(), hIn.size() * 2);

        std::vector<HostVisibleBuf*> bufs = {&bW, &bDummy, &bIn, &bOut, &bDummy, &bDummy, &bDummy, &bDummy};
        uint32_t gx = (OW * OH) / 8u;
        uint32_t gy = N / 32u;

        std::vector<uint16_t> cpuRef;
        if (verify_cpu) {
            cpuRef.resize(size_t(OW) * OH * N);
            const uint16_t quarter = float_to_fp16(0.25f);
            for (uint32_t py = 0; py < OH; ++py) {
                for (uint32_t px = 0; px < OW; ++px) {
                    float pooled[32]{};
                    for (uint32_t k = 0; k < K; ++k) {
                        uint16_t a00 = hIn[io_at_cpu(2 * px,     2 * py,     k, IW, IH, K)];
                        uint16_t a01 = hIn[io_at_cpu(2 * px + 1, 2 * py,     k, IW, IH, K)];
                        uint16_t a10 = hIn[io_at_cpu(2 * px,     2 * py + 1, k, IW, IH, K)];
                        uint16_t a11 = hIn[io_at_cpu(2 * px + 1, 2 * py + 1, k, IW, IH, K)];
                        uint16_t s = fp16_add(fp16_add(a00, a01), fp16_add(a10, a11));
                        pooled[k] = fp16_to_float(fp16_mul(s, quarter));
                    }
                    for (uint32_t n = 0; n < N; ++n) {
                        float acc = 0.0f;
                        uint32_t n_tile = n / 16u;
                        uint32_t n_sub = n % 16u;
                        for (uint32_t ki = 0; ki < 2u; ++ki) {
                            uint32_t tile_base = weight_half + (n_tile * 2u + ki) * 256u;
                            for (uint32_t kl = 0; kl < 16u; ++kl) {
                                float wv = fp16_to_float(weights[tile_base + n_sub * 16u + kl]);
                                acc += pooled[ki * 16u + kl] * wv;
                            }
                        }
                        cpuRef[io_at_cpu(px, py, n, OW, OH, N)] = float_to_fp16(acc);
                    }
                }
            }
        }

        auto eval = [&](const char* tag, const fs::path& spv) {
            bOut.zero();
            auto run = run_compute(ctx, spv, 32, bufs, gx, gy, 1, warmup, iters, pc, sizeof(pc));
            std::cout << "  [" << tag << "] pipeline_ok=" << run.pipeline_ok
                      << " (rc=" << run.create_rc << "), gpu_ms=" << run.elapsed_ms;
            if (verify_cpu && run.pipeline_ok) {
                std::vector<uint16_t> got(cpuRef.size());
                bOut.download(got.data(), got.size() * 2);
                double max_err = 0.0, sq = 0.0;
                size_t exact = 0, ulp1 = 0, nan_cnt = 0;
                for (size_t i = 0; i < cpuRef.size(); ++i) {
                    float g = fp16_to_float(got[i]);
                    float r = fp16_to_float(cpuRef[i]);
                    if (!std::isfinite(g)) { ++nan_cnt; continue; }
                    double e = std::fabs(double(g) - double(r));
                    max_err = std::max(max_err, e);
                    sq += e * e;
                    uint16_t u = fp16_ulp_dist(got[i], cpuRef[i]);
                    if (u == 0) ++exact;
                    if (u <= 1) ++ulp1;
                }
                double rmse = std::sqrt(sq / double(cpuRef.size()));
                double n_tot = double(cpuRef.size());
                std::cout << ", max_abs_err=" << max_err << ", rmse=" << rmse
                          << ", exact_fp16=" << (100.0 * double(exact) / n_tot) << "%"
                          << ", ulp<=1=" << (100.0 * double(ulp1) / n_tot) << "%"
                          << ", nonfinite=" << nan_cnt;
            }
            std::cout << "\n";
        };

        eval("Original B580 f03 SPV", b580_spv);
        eval("Ported  A770 f03 SPV", a770_spv);
    };

    run_case("Accuracy (320x320 -> 160x160)", 320, 320, true, 2, 5);
    run_case("720p Production Timing (672x384 -> 336x192)", 672, 384, false, 20, 100);
}

} // namespace

int main(int argc, char** argv) {
    try {
        bool do_exp1 = true, do_exp2 = false;
        for (int i = 1; i < argc; ++i) {
            if (std::string(argv[i]) == "--f03") { do_exp1 = false; do_exp2 = true; }
            if (std::string(argv[i]) == "--all") { do_exp1 = true; do_exp2 = true; }
        }
        fs::path exe_dir = fs::path(argv[0]).parent_path();
        fs::path shader_dir = exe_dir / "shaders";
        if (!fs::exists(shader_dir)) {
            shader_dir = fs::current_path() / "shaders";
        }
        VkCtx ctx;
        ctx.init();
        if (do_exp1) run_experiment1(ctx, shader_dir);
        if (do_exp2) run_experiment2_f03(ctx, shader_dir);
        return 0;
    } catch (const std::exception& e) {
        std::cerr << "FATAL: " << e.what() << "\n";
        return 1;
    }
}
