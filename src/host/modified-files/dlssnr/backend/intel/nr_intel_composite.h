#pragma once
#include "nr_input_contract.h"
#include "nr_input_compiler.h"
#include <d3d12.h>
#include <d3dcompiler.h>
#include <wrl/client.h>
#include <array>
#include <string>
#include <bit>
#include <cmath>
#include <algorithm>

namespace nrb {
using Microsoft::WRL::ComPtr;
inline void input_barrier(ID3D12GraphicsCommandList* list,ID3D12Resource* r,
    D3D12_RESOURCE_STATES before,D3D12_RESOURCE_STATES after) {
    if(!r||before==after)return;
    D3D12_RESOURCE_BARRIER b{};b.Type=D3D12_RESOURCE_BARRIER_TYPE_TRANSITION;
    b.Transition={r,D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES,before,after};list->ResourceBarrier(1,&b);
}
inline void input_uav_barrier(ID3D12GraphicsCommandList* list,ID3D12Resource* r) {
    D3D12_RESOURCE_BARRIER b{};b.Type=D3D12_RESOURCE_BARRIER_TYPE_UAV;b.UAV.pResource=r;list->ResourceBarrier(1,&b);
}
inline ComPtr<ID3D12Resource> input_texture(ID3D12Device* d,UINT w,UINT h,DXGI_FORMAT f,D3D12_RESOURCE_STATES initial=D3D12_RESOURCE_STATE_UNORDERED_ACCESS) {
    D3D12_RESOURCE_DESC desc{};desc.Dimension=D3D12_RESOURCE_DIMENSION_TEXTURE2D;
    desc.Width=w;desc.Height=h;desc.DepthOrArraySize=1;desc.MipLevels=1;desc.SampleDesc.Count=1;
    desc.Format=f;desc.Flags=D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS;
    D3D12_HEAP_PROPERTIES heap{};heap.Type=D3D12_HEAP_TYPE_DEFAULT;ComPtr<ID3D12Resource> r;
    d->CreateCommittedResource(&heap,D3D12_HEAP_FLAG_NONE,&desc,initial,nullptr,IID_PPV_ARGS(&r));
    return r;
}
inline bool input_source_format(DXGI_FORMAT f) {
    return f==DXGI_FORMAT_R11G11B10_FLOAT||f==DXGI_FORMAT_R16G16B16A16_FLOAT||
        f==DXGI_FORMAT_R10G10B10A2_UNORM||f==DXGI_FORMAT_R8G8B8A8_UNORM||
        f==DXGI_FORMAT_B8G8R8A8_UNORM||f==DXGI_FORMAT_R32G32B32A32_FLOAT;
}
inline InputStorage input_storage(DXGI_FORMAT f) {
    return f==DXGI_FORMAT_R10G10B10A2_UNORM?InputStorage::Unorm10:
        (f==DXGI_FORMAT_R8G8B8A8_UNORM||f==DXGI_FORMAT_B8G8R8A8_UNORM)?InputStorage::Unorm8:InputStorage::Float;
}
inline bool input_motion_format(DXGI_FORMAT f) {
    return f==DXGI_FORMAT_R16G16_FLOAT||f==DXGI_FORMAT_R32G32_FLOAT||
        f==DXGI_FORMAT_R16G16B16A16_FLOAT||f==DXGI_FORMAT_R32G32B32A32_FLOAT;
}
inline DXGI_FORMAT motion_srv_format(DXGI_FORMAT f) {
    switch(f) {
    case DXGI_FORMAT_R16G16_FLOAT:
    case DXGI_FORMAT_R16G16_TYPELESS: return DXGI_FORMAT_R16G16_FLOAT;
    case DXGI_FORMAT_R32G32_FLOAT:
    case DXGI_FORMAT_R32G32_TYPELESS: return DXGI_FORMAT_R32G32_FLOAT;
    case DXGI_FORMAT_R16G16B16A16_FLOAT:
    case DXGI_FORMAT_R16G16B16A16_TYPELESS: return DXGI_FORMAT_R16G16B16A16_FLOAT;
    case DXGI_FORMAT_R32G32B32A32_FLOAT:
    case DXGI_FORMAT_R32G32B32A32_TYPELESS: return DXGI_FORMAT_R32G32B32A32_FLOAT;
    case DXGI_FORMAT_R11G11B10_FLOAT: return DXGI_FORMAT_R11G11B10_FLOAT;
    default: return DXGI_FORMAT_UNKNOWN;
    }
}
inline bool input_exposure_format(DXGI_FORMAT f) {
    return f==DXGI_FORMAT_R16_FLOAT||f==DXGI_FORMAT_R32_FLOAT||input_motion_format(f)||
        f==DXGI_FORMAT_R11G11B10_FLOAT;
}
// Immutable shaders are cached per backend/device. Typed store support is checked
// for the actual destination; BGRA is admitted only on a device supporting it.
struct IntelInputShaders {
    ComPtr<ID3D12Device> device;ComPtr<ID3D12RootSignature> root;
    ComPtr<ID3D12PipelineState> prepare,normalize,composite,composite4;
    std::string error;
    bool Ensure(ID3D12Device* d,const std::wstring& path) {
        if(device.Get()==d&&root&&prepare&&normalize&&composite&&composite4)return true;
        device=d;
        D3D12_DESCRIPTOR_RANGE ranges[2]={{D3D12_DESCRIPTOR_RANGE_TYPE_SRV,6,0,0,0},
                                         {D3D12_DESCRIPTOR_RANGE_TYPE_UAV,7,0,0,0}};
        D3D12_ROOT_PARAMETER p[3]{};
        for(UINT i=0;i<2;++i){p[i].ParameterType=D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE;p[i].DescriptorTable={1,&ranges[i]};}
        p[2].ParameterType=D3D12_ROOT_PARAMETER_TYPE_CBV;p[2].Descriptor={0,0};
        D3D12_ROOT_SIGNATURE_DESC desc{};desc.NumParameters=3;desc.pParameters=p;
        ComPtr<ID3DBlob> blob,errors;
        if(FAILED(D3D12SerializeRootSignature(&desc,D3D_ROOT_SIGNATURE_VERSION_1,&blob,&errors))||
           FAILED(d->CreateRootSignature(0,blob->GetBufferPointer(),blob->GetBufferSize(),IID_PPV_ARGS(&root)))) {
            error="input root signature";return false;
        }
        const auto compile=[&](const char* entry,ComPtr<ID3D12PipelineState>& out) {
            ComPtr<ID3DBlob> code;
            const auto compiler=IntelInputCompiler();
            if(!compiler){error="System32 d3dcompiler_47.dll unavailable";return false;}
            if(FAILED(compiler(path.c_str(),nullptr,nullptr,entry,"cs_5_0",
                D3DCOMPILE_OPTIMIZATION_LEVEL3|D3DCOMPILE_IEEE_STRICTNESS,0,&code,&errors))) {
                error=errors?std::string(static_cast<const char*>(errors->GetBufferPointer()),errors->GetBufferSize()):"input shader missing";
                return false;
            }
            D3D12_COMPUTE_PIPELINE_STATE_DESC pd{};pd.pRootSignature=root.Get();
            pd.CS={code->GetBufferPointer(),code->GetBufferSize()};
            return SUCCEEDED(d->CreateComputePipelineState(&pd,IID_PPV_ARGS(&out)));
        };
        return compile("prepare",prepare)&&compile("normalize",normalize)&&
            compile("composite",composite)&&compile("composite_f16",composite4);
    }
};
struct IntelInputConstants {
    uint32_t width,height,sourceX,sourceY,sourceWidth,sourceHeight,motionWidth,motionHeight;
    uint32_t motionX,motionY;float motionScaleX,motionScaleY;
    uint32_t encoding,curve,hdr,feed;
    float divisor,preExposure,exposureScale,strength;
    float shadowFloor,shadowRange,hdrKnee,chromaClamp;
    uint32_t token,useMotion;float attack,release;
    uint32_t governor;float snap,styleSat;uint32_t styleMode;
    float gradeStrength,styleExposure,styleContrast,extrapolation;
    float grade[16];
    uint32_t depthWidth,depthHeight,depthX,depthY,useDepth;
    float lookDarken,lookMaxBrighten,lookMaxDarken,sharpness;
    float inputGain;
    float fastPasses,fastPassesFine,fastPassesHaloLimit;
    uint32_t bilateralRecover;
    float colourLimit,hdrProtect;
    uint32_t hudFix,autoExposure,frameReuseActive;
    float reservedFlagship;
    float skinDetail,skinColour,envDetail,envColour;
    float preExposureEv,preContrast,preSaturation,preBias;
    uint32_t preEnabled,showSkinMask,dynResActive,depthInverted;
    float skinStructure,skinLift,figurineAo,figurineClarity;
    float figurineBloom,figurineCurveStrength;uint32_t figurineToneCurve,figurineEnabled;
};
static_assert(sizeof(IntelInputConstants)==92*4);
// Each retained recipe owns proxy, guides, normalization and two immutable heaps.
// Norm retains the pre-execution state; replay never advances the exposure stream.
class IntelInputAdapter {
    ComPtr<ID3D12Resource> proxy_,motion_,depth_,norm_,commit_,source_,gameMotion_,gameDepth_,exposure_,destination_,cbBuf_;
    ComPtr<ID3D12DescriptorHeap> heap_;
    uint8_t* cbPtr_=nullptr;
    IntelInputShaders* shaders_=nullptr;UINT stride_=0;
    IntelInputConstants c_{};DXGI_FORMAT format_=DXGI_FORMAT_UNKNOWN;
    D3D12_CPU_DESCRIPTOR_HANDLE cpu(UINT slot) const {
        auto h=heap_->GetCPUDescriptorHandleForHeapStart();h.ptr+=SIZE_T(slot)*stride_;return h;
    }
    void srv(UINT slot,ID3D12Resource* r,DXGI_FORMAT f) {
        D3D12_SHADER_RESOURCE_VIEW_DESC d{};d.Format=f;d.ViewDimension=D3D12_SRV_DIMENSION_TEXTURE2D;
        d.Shader4ComponentMapping=D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING;d.Texture2D.MipLevels=1;
        shaders_->device->CreateShaderResourceView(r,&d,cpu(slot));
    }
    void uav(UINT slot,ID3D12Resource* r,DXGI_FORMAT f) {
        D3D12_UNORDERED_ACCESS_VIEW_DESC d{};d.Format=f;d.ViewDimension=D3D12_UAV_DIMENSION_TEXTURE2D;
        shaders_->device->CreateUnorderedAccessView(r,nullptr,&d,cpu(slot));
    }
    void Bind(ID3D12GraphicsCommandList* list,ID3D12PipelineState* pso,bool composite=false) {
        ID3D12DescriptorHeap* heaps[]={heap_.Get()};list->SetDescriptorHeaps(1,heaps);
        list->SetComputeRootSignature(shaders_->root.Get());
        auto h=heap_->GetGPUDescriptorHandleForHeapStart();if(composite)h.ptr+=13*UINT64(stride_);
        list->SetComputeRootDescriptorTable(0,h);h.ptr+=6*UINT64(stride_);list->SetComputeRootDescriptorTable(1,h);
        const UINT cbOff=composite?512u:0u;
        std::memcpy(cbPtr_+cbOff,&c_,sizeof(c_));
        list->SetComputeRootConstantBufferView(2,cbBuf_->GetGPUVirtualAddress()+cbOff);
        list->SetPipelineState(pso);
    }
public:
    ~IntelInputAdapter() { if(cbBuf_&&cbPtr_) cbBuf_->Unmap(0,nullptr); cbPtr_=nullptr; }
    ID3D12Resource* proxy_color()const{return proxy_.Get();}
    ID3D12Resource* nr_motion()const{return motion_.Get();}
    ID3D12Resource* nr_depth()const{return c_.useDepth?depth_.Get():nullptr;}
    ID3D12Resource* normalization_for_test()const{return norm_.Get();}
    const IntelInputConstants& constants()const{return c_;}
    bool Initialize(IntelInputShaders* shaders,ID3D12Resource* source,ID3D12Resource* motion,
        ID3D12Resource* exposure,ID3D12Resource* depth,DXGI_FORMAT depthViewFormat,ID3D12Resource* destination,ID3D12Resource* commit,
        const IntelInputConstants& constants) {
        if(!shaders||!source||!destination||!commit)return false;
        shaders_=shaders;c_=constants;source_=source;gameMotion_=motion;exposure_=exposure;
        destination_=destination;commit_=commit;gameDepth_=depth;format_=source->GetDesc().Format;
        auto* d=shaders->device.Get();
        for(auto* resource:{source,motion,exposure,depth,destination,commit})if(resource) {
            ComPtr<ID3D12Device> owner;
            if(FAILED(resource->GetDevice(IID_PPV_ARGS(&owner)))||owner.Get()!=d)return false;
        }
        if(source->GetDesc().Flags&D3D12_RESOURCE_FLAG_DENY_SHADER_RESOURCE)return false;
        D3D12_FEATURE_DATA_FORMAT_SUPPORT support{};support.Format=format_;
        if(!input_source_format(format_)||FAILED(d->CheckFeatureSupport(D3D12_FEATURE_FORMAT_SUPPORT,&support,sizeof(support)))||
           !(support.Support1&D3D12_FORMAT_SUPPORT1_SHADER_LOAD)||!(support.Support2&D3D12_FORMAT_SUPPORT2_UAV_TYPED_STORE))return false;
        proxy_=input_texture(d,c_.width,c_.height,DXGI_FORMAT_R32G32B32A32_FLOAT,D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE);
        motion_=input_texture(d,c_.width,c_.height,DXGI_FORMAT_R16G16_FLOAT,D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE);
        if(c_.useDepth)depth_=input_texture(d,c_.width,c_.height,DXGI_FORMAT_R32_FLOAT,D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE);
        norm_=input_texture(d,2,1,DXGI_FORMAT_R32G32B32A32_FLOAT);
        if(!proxy_||!motion_||(c_.useDepth&&!depth_)||!norm_)return false;
        {
            D3D12_HEAP_PROPERTIES up{};up.Type=D3D12_HEAP_TYPE_UPLOAD;
            D3D12_RESOURCE_DESC bd{};bd.Dimension=D3D12_RESOURCE_DIMENSION_BUFFER;bd.Width=1024;bd.Height=1;
            bd.DepthOrArraySize=1;bd.MipLevels=1;bd.SampleDesc.Count=1;bd.Layout=D3D12_TEXTURE_LAYOUT_ROW_MAJOR;
            if(FAILED(d->CreateCommittedResource(&up,D3D12_HEAP_FLAG_NONE,&bd,D3D12_RESOURCE_STATE_GENERIC_READ,nullptr,IID_PPV_ARGS(&cbBuf_))))return false;
            D3D12_RANGE rr{0,0};
            if(FAILED(cbBuf_->Map(0,&rr,reinterpret_cast<void**>(&cbPtr_)))||!cbPtr_)return false;
        }
        D3D12_DESCRIPTOR_HEAP_DESC hd{};hd.Type=D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV;
        hd.NumDescriptors=26;hd.Flags=D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE;
        if(FAILED(d->CreateDescriptorHeap(&hd,IID_PPV_ARGS(&heap_))))return false;
        stride_=d->GetDescriptorHandleIncrementSize(hd.Type);
        for(UINT offset:{0u,13u}) {
            srv(offset,source,format_);
            if(offset==0u) {
                const DXGI_FORMAT mvFmt = motion ? motion_srv_format(motion->GetDesc().Format) : DXGI_FORMAT_R16G16_FLOAT;
                srv(offset+1,motion,mvFmt!=DXGI_FORMAT_UNKNOWN?mvFmt:DXGI_FORMAT_R16G16_FLOAT);
            } else {
                srv(offset+1,motion_.Get(),DXGI_FORMAT_R16G16_FLOAT);
            }
            srv(offset+2,nullptr,DXGI_FORMAT_R32G32B32A32_FLOAT);
            if(offset==0u) {
                srv(offset+3,exposure,exposure?exposure->GetDesc().Format:DXGI_FORMAT_R32_FLOAT);
            } else {
                srv(offset+3,nullptr,DXGI_FORMAT_R32G32B32A32_FLOAT);
            }
            // Prepare doesn't read its proxy SRV; bind null to avoid an SRV/UAV alias.
            srv(offset+4,offset?proxy_.Get():nullptr,DXGI_FORMAT_R32G32B32A32_FLOAT);
            srv(offset+5,offset?(c_.useDepth?depth_.Get():nullptr):depth,offset?DXGI_FORMAT_R32_FLOAT:depthViewFormat);
            uav(offset+6,offset?nullptr:proxy_.Get(),DXGI_FORMAT_R32G32B32A32_FLOAT);
            uav(offset+7,offset?nullptr:motion_.Get(),DXGI_FORMAT_R16G16_FLOAT);
            uav(offset+8,format_==DXGI_FORMAT_R11G11B10_FLOAT?destination:nullptr,format_);
            uav(offset+9,format_!=DXGI_FORMAT_R11G11B10_FLOAT?destination:nullptr,format_);
            uav(offset+10,norm_.Get(),DXGI_FORMAT_R32G32B32A32_FLOAT);
            uav(offset+11,commit,DXGI_FORMAT_R32G32B32A32_FLOAT);
            uav(offset+12,offset?nullptr:depth_.Get(),DXGI_FORMAT_R32_FLOAT);
        }
        return true;
    }
    void RecordPrepare(ID3D12GraphicsCommandList* list,D3D12_RESOURCE_STATES sourceState,
        D3D12_RESOURCE_STATES motionState,D3D12_RESOURCE_STATES exposureState,D3D12_RESOURCE_STATES depthState) {
        input_barrier(list,source_.Get(),sourceState,D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE);
        input_barrier(list,gameMotion_.Get(),motionState,D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE);
        input_barrier(list,gameDepth_.Get(),depthState,D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE);
        input_barrier(list,exposure_.Get(),exposureState,D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE);
        if(c_.hdr&&c_.divisor==0) {
            input_uav_barrier(list,commit_.Get());input_uav_barrier(list,norm_.Get());
            Bind(list,shaders_->normalize.Get());list->Dispatch(1,1,1);input_uav_barrier(list,norm_.Get());
        }
        Bind(list,shaders_->prepare.Get());list->Dispatch((c_.width+7)/8,(c_.height+7)/8,1);
        input_barrier(list,proxy_.Get(),D3D12_RESOURCE_STATE_UNORDERED_ACCESS,D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE);
        input_barrier(list,motion_.Get(),D3D12_RESOURCE_STATE_UNORDERED_ACCESS,D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE);
        input_barrier(list,depth_.Get(),D3D12_RESOURCE_STATE_UNORDERED_ACCESS,D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE);
        input_barrier(list,source_.Get(),D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE,sourceState);
        input_barrier(list,gameMotion_.Get(),D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE,motionState);
        input_barrier(list,exposure_.Get(),D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE,exposureState);
        input_barrier(list,gameDepth_.Get(),D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE,depthState);
    }
    bool RecordComposite(ID3D12GraphicsCommandList* list,ID3D12Resource* neural,
        D3D12_RESOURCE_STATES sourceState,float shadowFloor,float knee,
        uint32_t style,float intensity,
        const std::array<float,16>& gradeParams={1.f,1.f,0.f,0.f,0.f,0.f,0.f,0.f,0.f,0.f,1.f,0.f,0.f,0.f,1.f,1.f},
        float lookDarken=1.f,float lookMaxBrighten=0.f,float lookMaxDarken=0.f,float sharpness=0.f,
        float fastPasses=1.f,float fastPassesFine=1.f,float fastPassesHaloLimit=0.75f,
        bool bilateralRecover=true,float colourLimit=0.65f,float hdrProtect=0.50f,
        bool hudFix=true,bool frameReuseActive=false,
        float skinDetail=1.f,float skinColour=1.f,float envDetail=1.f,float envColour=1.f,bool showSkinMask=false,
        ID3D12Resource* prevProxy=nullptr,
        float skinStructure=0.f,float skinLift=0.f,
        bool figurineEnabled=false,float figurineAo=0.f,float figurineClarity=0.f,
        float figurineBloom=0.f,uint32_t figurineToneCurve=0u,float figurineCurveStrength=0.f) {
        if(!neural||neural->GetDesc().Width!=c_.width||neural->GetDesc().Height!=c_.height||
           neural->GetDesc().Format!=DXGI_FORMAT_R32G32B32A32_FLOAT)return false;
        srv(15,neural,DXGI_FORMAT_R32G32B32A32_FLOAT);
        const bool reuseReady=frameReuseActive&&prevProxy&&
            prevProxy->GetDesc().Width==c_.width&&prevProxy->GetDesc().Height==c_.height&&
            prevProxy->GetDesc().Format==DXGI_FORMAT_R32G32B32A32_FLOAT;
        srv(16,reuseReady?prevProxy:nullptr,DXGI_FORMAT_R32G32B32A32_FLOAT);
        c_.shadowFloor=shadowFloor;c_.hdrKnee=knee;c_.styleMode=style<=2?style:0;
        c_.gradeStrength=std::clamp(intensity,0.0f,1.0f);
        c_.styleSat=style==1?.90f:style==2?.85f:1.f;
        c_.styleExposure=std::exp2(-.10f);c_.styleContrast=-.25f;
        std::copy(gradeParams.begin(),gradeParams.end(),c_.grade);
        c_.lookDarken=lookDarken;c_.lookMaxBrighten=lookMaxBrighten;c_.lookMaxDarken=lookMaxDarken;c_.sharpness=sharpness;
        c_.fastPasses=fastPasses;c_.fastPassesFine=fastPassesFine;c_.fastPassesHaloLimit=fastPassesHaloLimit;
        c_.bilateralRecover=bilateralRecover?1u:0u;c_.colourLimit=colourLimit;c_.hdrProtect=hdrProtect;
        c_.hudFix=hudFix?1u:0u;c_.frameReuseActive=reuseReady?1u:0u;
        c_.skinDetail=skinDetail;c_.skinColour=skinColour;c_.envDetail=envDetail;c_.envColour=envColour;
        c_.showSkinMask=showSkinMask?1u:0u;
        c_.skinStructure=skinStructure;c_.skinLift=skinLift;
        c_.figurineEnabled=figurineEnabled?1u:0u;c_.figurineAo=figurineAo;c_.figurineClarity=figurineClarity;
        c_.figurineBloom=figurineBloom;c_.figurineToneCurve=figurineToneCurve;c_.figurineCurveStrength=figurineCurveStrength;
        input_barrier(list,source_.Get(),sourceState,D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE);
        input_barrier(list,destination_.Get(),D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE,D3D12_RESOURCE_STATE_UNORDERED_ACCESS);
        Bind(list,format_==DXGI_FORMAT_R11G11B10_FLOAT?shaders_->composite.Get():shaders_->composite4.Get(),true);
        list->Dispatch((c_.width+7)/8,(c_.height+7)/8,1);
        input_barrier(list,destination_.Get(),D3D12_RESOURCE_STATE_UNORDERED_ACCESS,D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE);
        input_barrier(list,source_.Get(),D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE,sourceState);
        return true;
    }
};
} // namespace nrb
