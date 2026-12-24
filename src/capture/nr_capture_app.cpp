// OptiScaler-NR-Capture.exe - External Window/Monitor WGC + D3D11On12 + D3D12 + nrvk_bridge.dll
// v0.9.10: Fixed swapchain UAV DeviceRemoved & D3D11On12 BGRA/state mismatch, added 4 presets,
//          full color palette, A770NR1 share code parser, F7 preset cycle, and capture_live.ini hot-reload.

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif

#include <windows.h>
#include <windowsx.h>
#include <shellapi.h>
#include <dwmapi.h>
#include <d3d12.h>
#include <d3d11.h>
#include <dxgi1_4.h>
#include <d3dcompiler.h>
#include <wrl/client.h>

#include <winrt/base.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Graphics.Capture.h>
#include <winrt/Windows.Graphics.DirectX.h>
#include <winrt/Windows.Graphics.DirectX.Direct3D11.h>
#include <windows.graphics.capture.interop.h>
#include <windows.graphics.directx.direct3d11.interop.h>

#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iomanip>
#include <sstream>
#include <string>
#include <vector>

#include "nr_intel_composite.h"
#include "nr_intel_runtime.h"

#pragma comment(lib, "d3d12.lib")
#pragma comment(lib, "d3d11.lib")
#pragma comment(lib, "dxgi.lib")
#pragma comment(lib, "d3dcompiler.lib")
#pragma comment(lib, "dwmapi.lib")
#pragma comment(lib, "windowsapp.lib")
#pragma comment(lib, "user32.lib")
#pragma comment(lib, "gdi32.lib")
#pragma comment(lib, "shell32.lib")

using Microsoft::WRL::ComPtr;

namespace {

// -----------------------------------------------------------------------------
// Logging
// -----------------------------------------------------------------------------
std::wstring GetExeDir() {
    wchar_t buf[MAX_PATH]{};
    GetModuleFileNameW(nullptr, buf, MAX_PATH);
    std::filesystem::path p(buf);
    return p.parent_path().wstring();
}

void LogMsg(const std::string& msg) {
    static std::string logPath = []() {
        std::filesystem::path dir = std::filesystem::path(GetExeDir()) / L"logs";
        std::error_code ec;
        std::filesystem::create_directories(dir, ec);
        return (dir / L"capture.log").string();
    }();
    std::ofstream f(logPath, std::ios::app);
    if (!f) return;
    SYSTEMTIME st{};
    GetLocalTime(&st);
    char ts[64];
    std::snprintf(ts, sizeof(ts), "%04u-%02u-%02u %02u:%02u:%02u.%03u",
        st.wYear, st.wMonth, st.wDay, st.wHour, st.wMinute, st.wSecond, st.wMilliseconds);
    f << "[" << ts << "] " << msg << "\n";
}

std::string HexHr(HRESULT hr) {
    char buf[32];
    std::snprintf(buf, sizeof(buf), "0x%08X", static_cast<unsigned>(hr));
    return std::string(buf);
}

std::string WideToUtf8(const std::wstring& ws) {
    if (ws.empty()) return {};
    int len = WideCharToMultiByte(CP_UTF8, 0, ws.c_str(), static_cast<int>(ws.size()), nullptr, 0, nullptr, nullptr);
    std::string s(len, '\0');
    WideCharToMultiByte(CP_UTF8, 0, ws.c_str(), static_cast<int>(ws.size()), s.data(), len, nullptr, nullptr);
    return s;
}

std::wstring Utf8ToWide(const std::string& s) {
    if (s.empty()) return {};
    int len = MultiByteToWideChar(CP_UTF8, 0, s.c_str(), static_cast<int>(s.size()), nullptr, 0);
    std::wstring ws(len, L'\0');
    MultiByteToWideChar(CP_UTF8, 0, s.c_str(), static_cast<int>(s.size()), ws.data(), len);
    return ws;
}

// -----------------------------------------------------------------------------
// Model directory helper (nrvk_bridge.dll requires ASCII-safe path)
// -----------------------------------------------------------------------------
std::wstring ResolveModelDir(uint32_t model) {
    const wchar_t* sub = (model == 0) ? L"small" : L"full";
    std::filesystem::path exeDir = GetExeDir();
    std::filesystem::path cand = exeDir / L"payload" / L"nr-intel" / sub;
    if (!std::filesystem::exists(cand / L"nrvk_bridge.dll")) {
        auto alt = exeDir / L"nr-intel" / sub;
        if (std::filesystem::exists(alt / L"nrvk_bridge.dll")) cand = alt;
    }
    std::wstring wpath = cand.wstring();
    bool hasNonAscii = false;
    for (wchar_t ch : wpath) {
        if (ch > 0x7F) { hasNonAscii = true; break; }
    }
    if (hasNonAscii) {
        DWORD need = GetShortPathNameW(wpath.c_str(), nullptr, 0);
        if (need > 0) {
            std::wstring shortBuf(need, L'\0');
            DWORD got = GetShortPathNameW(wpath.c_str(), shortBuf.data(), need);
            if (got > 0 && got < need) {
                shortBuf.resize(got);
                wpath = shortBuf;
            }
        }
    }
    return wpath;
}

// -----------------------------------------------------------------------------
// Options, Presets, Palette & Share Code
// -----------------------------------------------------------------------------
struct Options {
    std::string preset = "3d_anime"; // 3d_anime (alias video), 2d_anime, cinema, game
    HWND targetHwnd = nullptr;
    bool monitorCapture = false;
    bool selfTest = false;
    bool selfTestWgc = false;
    bool overlay = true;
    bool nrEnabled = true;
    bool splitView = false;

    // Neural model & cadence
    uint32_t networkModel = 1; // 0=Balanced, 1=Quality
    uint32_t inputHeight = 540;
    uint32_t passes = 1;
    bool frameReuse = true;
    float fastPasses = 1.45f;
    float fastPassesFine = 1.05f;
    float fastPassesHaloLimit = 0.75f;
    float shadowHold = 0.55f;
    float colourLimit = 0.38f;
    float hdrProtect = 0.45f;
    float sharpness = 0.20f;

    // Look & Color Palette (wired to grade[16])
    uint32_t style = 0;       // 0=Natural, 1=Warm, 2=Cool, etc.
    float intensity = 1.0f;
    float colorStrength = 1.0f;
    float detailStrength = 1.0f;
    float highlightGuard = 0.0f;
    uint32_t gradingMode = 1; // 0=off, 1=post, 2=pre
    float exposureEv = 0.0f;
    float shadows = 0.0f;
    float midtones = 0.0f;
    float highlights = 0.0f;
    float blacks = 0.0f;
    float whites = 0.0f;
    float contrast = 0.06f;
    float saturation = 1.08f;
    float vibrance = 0.14f;
    float temperatureK = 6500.0f;
    float tint = 0.0f;
    float lookBrighten = 1.0f;
    float lookDarken = 1.0f;

    // Skin & Environment
    bool skinEnabled = true;
    float skinStructure = -0.45f;
    float skinLift = 0.35f;
    float skinDetail = 0.90f;
    float skinColour = 1.00f;
    float envDetail = 1.25f;
    float envColour = 1.05f;

    // Built-in ReShade Figurine Suite
    bool figurineEnabled = true;
    float figurineAo = 0.45f;
    float figurineClarity = 0.45f;
    float figurineBloom = 0.28f;
    uint32_t figurineToneCurve = 3; // 0=Off, 1=ACES, 2=Filmic, 3=AgX
    float figurineCurveStrength = 0.55f;

    std::string shareCode;
};

void ApplyPreset(Options& opt, const std::string& name) {
    std::string p = name;
    for (char& c : p) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    if (p == "video") p = "3d_anime";
    if (p != "3d_anime" && p != "2d_anime" && p != "cinema" && p != "game") p = "3d_anime";
    opt.preset = p;

    // Common defaults
    opt.style = 0;
    opt.intensity = 1.0f;
    opt.colorStrength = 1.0f;
    opt.detailStrength = 1.0f;
    opt.highlightGuard = 0.0f;
    opt.exposureEv = 0.0f;
    opt.shadows = 0.0f;
    opt.midtones = 0.0f;
    opt.highlights = 0.0f;
    opt.blacks = 0.0f;
    opt.whites = 0.0f;
    opt.temperatureK = 6500.0f;
    opt.tint = 0.0f;
    opt.lookBrighten = 1.0f;
    opt.lookDarken = 1.0f;
    opt.passes = 1;
    opt.inputHeight = 540;
    opt.frameReuse = true;
    opt.skinEnabled = true;

    if (p == "3d_anime") {
        opt.networkModel = 1;
        opt.fastPasses = 1.45f;
        opt.fastPassesFine = 1.05f;
        opt.fastPassesHaloLimit = 0.75f;
        opt.shadowHold = 0.55f;
        opt.colourLimit = 0.38f;
        opt.hdrProtect = 0.45f;
        opt.skinStructure = -0.45f;
        opt.skinLift = 0.35f;
        opt.skinDetail = 0.90f;
        opt.skinColour = 1.00f;
        opt.envDetail = 1.25f;
        opt.envColour = 1.05f;
        opt.figurineEnabled = true;
        opt.figurineAo = 0.45f;
        opt.figurineClarity = 0.45f;
        opt.figurineBloom = 0.28f;
        opt.figurineToneCurve = 3; // AgX
        opt.figurineCurveStrength = 0.55f;
        opt.sharpness = 0.20f;
        opt.gradingMode = 1;
        opt.contrast = 0.06f;
        opt.saturation = 1.08f;
        opt.vibrance = 0.14f;
    } else if (p == "2d_anime") {
        opt.networkModel = 1;
        opt.fastPasses = 1.25f;
        opt.fastPassesFine = 1.15f;
        opt.fastPassesHaloLimit = 0.80f;
        opt.shadowHold = 0.60f;
        opt.colourLimit = 0.48f;
        opt.hdrProtect = 0.55f;
        opt.skinStructure = -0.25f;
        opt.skinLift = 0.25f;
        opt.skinDetail = 0.95f;
        opt.skinColour = 1.02f;
        opt.envDetail = 1.15f;
        opt.envColour = 1.08f;
        opt.figurineEnabled = true;
        opt.figurineAo = 0.25f;
        opt.figurineClarity = 0.35f;
        opt.figurineBloom = 0.32f;
        opt.figurineToneCurve = 2; // Filmic
        opt.figurineCurveStrength = 0.40f;
        opt.sharpness = 0.25f;
        opt.gradingMode = 1;
        opt.exposureEv = 0.05f;
        opt.contrast = 0.04f;
        opt.saturation = 1.12f;
        opt.vibrance = 0.18f;
        opt.highlights = 0.05f;
    } else if (p == "cinema") {
        opt.networkModel = 0;
        opt.fastPasses = 1.30f;
        opt.fastPassesFine = 1.00f;
        opt.fastPassesHaloLimit = 0.70f;
        opt.shadowHold = 0.45f;
        opt.colourLimit = 0.55f;
        opt.hdrProtect = 0.60f;
        opt.skinStructure = 0.15f;
        opt.skinLift = 0.12f;
        opt.skinDetail = 1.05f;
        opt.skinColour = 1.00f;
        opt.envDetail = 1.15f;
        opt.envColour = 1.00f;
        opt.figurineEnabled = true;
        opt.figurineAo = 0.35f;
        opt.figurineClarity = 0.30f;
        opt.figurineBloom = 0.15f;
        opt.figurineToneCurve = 1; // ACES
        opt.figurineCurveStrength = 0.65f;
        opt.sharpness = 0.15f;
        opt.gradingMode = 1;
        opt.contrast = 0.10f;
        opt.saturation = 0.96f;
        opt.vibrance = 0.08f;
        opt.shadows = -0.04f;
        opt.highlights = -0.06f;
    } else { // game
        opt.networkModel = 1;
        opt.fastPasses = 1.10f;
        opt.fastPassesFine = 1.00f;
        opt.fastPassesHaloLimit = 0.75f;
        opt.shadowHold = 0.50f;
        opt.colourLimit = 0.60f;
        opt.hdrProtect = 0.50f;
        opt.skinStructure = -0.20f;
        opt.skinLift = 0.20f;
        opt.skinDetail = 1.00f;
        opt.skinColour = 1.00f;
        opt.envDetail = 1.10f;
        opt.envColour = 1.00f;
        opt.figurineEnabled = false;
        opt.figurineAo = 0.0f;
        opt.figurineClarity = 0.0f;
        opt.figurineBloom = 0.0f;
        opt.figurineToneCurve = 0;
        opt.figurineCurveStrength = 0.0f;
        opt.sharpness = 0.15f;
        opt.gradingMode = 0;
        opt.contrast = 0.0f;
        opt.saturation = 1.0f;
        opt.vibrance = 0.0f;
    }
}

uint16_t Crc16Ccitt(const std::string& data) {
    uint16_t crc = 0xFFFFu;
    for (unsigned char b : data) {
        crc ^= static_cast<uint16_t>(b) << 8;
        for (int i = 0; i < 8; ++i) {
            crc = (crc & 0x8000u) ? static_cast<uint16_t>((crc << 1) ^ 0x1021u) : static_cast<uint16_t>(crc << 1);
        }
    }
    return crc;
}

bool ApplyShareCode(Options& opt, const std::string& raw) {
    std::string code = raw;
    // trim whitespace
    while (!code.empty() && std::isspace(static_cast<unsigned char>(code.front()))) code.erase(code.begin());
    while (!code.empty() && std::isspace(static_cast<unsigned char>(code.back()))) code.pop_back();
    const std::string prefix = "A770NR1:";
    if (code.rfind(prefix, 0) != 0) return false;
    auto hashPos = code.rfind('#');
    if (hashPos == std::string::npos || hashPos <= prefix.size()) return false;
    std::string body = code.substr(prefix.size(), hashPos - prefix.size());
    std::string crcHex = code.substr(hashPos + 1);
    if (crcHex.size() != 4) return false;
    uint16_t expected = 0;
    try {
        expected = static_cast<uint16_t>(std::stoul(crcHex, nullptr, 16));
    } catch (...) {
        return false;
    }
    if (Crc16Ccitt(body) != expected) {
        LogMsg("ShareCode CRC mismatch: " + code);
        return false;
    }

    std::stringstream ss(body);
    std::string item;
    while (std::getline(ss, item, ';')) {
        auto eq = item.find('=');
        if (eq == std::string::npos) continue;
        std::string k = item.substr(0, eq);
        std::string v = item.substr(eq + 1);
        auto flt = [&](float& dst) { try { dst = std::stof(v); } catch (...) {} };
        auto u32 = [&](uint32_t& dst) { try { dst = static_cast<uint32_t>(std::stoul(v)); } catch (...) {} };
        auto bl = [&](bool& dst) { dst = (v == "1" || v == "true" || v == "True"); };

        if (k == "st") u32(opt.style);
        else if (k == "in") flt(opt.intensity);
        else if (k == "sr") { /* inputHeight/ratio */ uint32_t h = 540; u32(h); if (h >= 360 && h <= 1440) opt.inputHeight = h; }
        else if (k == "tn") u32(opt.networkModel);
        else if (k == "am") u32(opt.gradingMode);
        else if (k == "sk") flt(opt.skinStructure);
        else if (k == "se") bl(opt.skinEnabled);
        else if (k == "ds") flt(opt.detailStrength);
        else if (k == "sh") flt(opt.shadowHold);
        else if (k == "dl") flt(opt.lookDarken);
        else if (k == "cl") flt(opt.colourLimit);
        else if (k == "ev") flt(opt.exposureEv);
        else if (k == "sw") flt(opt.shadows);
        else if (k == "mt") flt(opt.midtones);
        else if (k == "hl") flt(opt.highlights);
        else if (k == "bk") flt(opt.blacks);
        else if (k == "wh") flt(opt.whites);
        else if (k == "ct") flt(opt.contrast);
        else if (k == "sa") flt(opt.saturation);
        else if (k == "vb") flt(opt.vibrance);
        else if (k == "tk") flt(opt.temperatureK);
        else if (k == "tt") flt(opt.tint);
        else if (k == "sp") flt(opt.sharpness);
        else if (k == "ps") u32(opt.passes);
        else if (k == "fr") bl(opt.frameReuse);
        else if (k == "fp") flt(opt.fastPasses);
        else if (k == "ff") flt(opt.fastPassesFine);
        else if (k == "fh") flt(opt.fastPassesHaloLimit);
        else if (k == "kl") flt(opt.shadowHold);
        else if (k == "hp") flt(opt.hdrProtect);
        else if (k == "sd") flt(opt.skinDetail);
        else if (k == "sc") flt(opt.skinColour);
        else if (k == "ed") flt(opt.envDetail);
        else if (k == "ec") flt(opt.envColour);
        else if (k == "sl") flt(opt.skinLift);
        else if (k == "fe") bl(opt.figurineEnabled);
        else if (k == "fao") flt(opt.figurineAo);
        else if (k == "fcl") flt(opt.figurineClarity);
        else if (k == "fbl") flt(opt.figurineBloom);
        else if (k == "ftc") u32(opt.figurineToneCurve);
        else if (k == "fcs") flt(opt.figurineCurveStrength);
    }
    opt.shareCode = code;
    LogMsg("Applied ShareCode successfully.");
    return true;
}

void LoadLiveIni(Options& opt, const std::filesystem::path& iniPath) {
    std::ifstream f(iniPath);
    if (!f) return;
    std::string line;
    std::string shareCodeVal;
    while (std::getline(f, line)) {
        if (line.empty() || line[0] == '#' || line[0] == ';' || line[0] == '[') continue;
        auto eq = line.find('=');
        if (eq == std::string::npos) continue;
        std::string k = line.substr(0, eq);
        std::string v = line.substr(eq + 1);
        while (!k.empty() && std::isspace(static_cast<unsigned char>(k.back()))) k.pop_back();
        while (!v.empty() && std::isspace(static_cast<unsigned char>(v.front()))) v.erase(v.begin());
        while (!v.empty() && std::isspace(static_cast<unsigned char>(v.back()))) v.pop_back();

        if (k == "Preset") { ApplyPreset(opt, v); }
        else if (k == "ShareCode") { shareCodeVal = v; }
    }
    if (!shareCodeVal.empty()) {
        ApplyShareCode(opt, shareCodeVal);
    }
    // Second pass for explicit overrides
    f.clear();
    f.seekg(0);
    while (std::getline(f, line)) {
        if (line.empty() || line[0] == '#' || line[0] == ';' || line[0] == '[') continue;
        auto eq = line.find('=');
        if (eq == std::string::npos) continue;
        std::string k = line.substr(0, eq);
        std::string v = line.substr(eq + 1);
        while (!k.empty() && std::isspace(static_cast<unsigned char>(k.back()))) k.pop_back();
        while (!v.empty() && std::isspace(static_cast<unsigned char>(v.front()))) v.erase(v.begin());
        while (!v.empty() && std::isspace(static_cast<unsigned char>(v.back()))) v.pop_back();

        auto flt = [&](float& dst) { try { dst = std::stof(v); } catch (...) {} };
        auto u32 = [&](uint32_t& dst) { try { dst = static_cast<uint32_t>(std::stoul(v)); } catch (...) {} };
        auto bl = [&](bool& dst) { dst = (v == "1" || v == "true" || v == "True"); };

        if (k == "NetworkModel") u32(opt.networkModel);
        else if (k == "InputHeight") u32(opt.inputHeight);
        else if (k == "Passes") u32(opt.passes);
        else if (k == "FrameReuse") bl(opt.frameReuse);
        else if (k == "SkinStructure") flt(opt.skinStructure);
        else if (k == "SkinLift") flt(opt.skinLift);
        else if (k == "FigurineEnabled") bl(opt.figurineEnabled);
        else if (k == "FigurineAo") flt(opt.figurineAo);
        else if (k == "FigurineClarity") flt(opt.figurineClarity);
        else if (k == "FigurineBloom") flt(opt.figurineBloom);
        else if (k == "FigurineToneCurve") u32(opt.figurineToneCurve);
        else if (k == "FigurineCurveStrength") flt(opt.figurineCurveStrength);
        else if (k == "ExposureEv") flt(opt.exposureEv);
        else if (k == "Contrast") flt(opt.contrast);
        else if (k == "Saturation") flt(opt.saturation);
        else if (k == "Vibrance") flt(opt.vibrance);
        else if (k == "TemperatureK") flt(opt.temperatureK);
        else if (k == "Tint") flt(opt.tint);
        else if (k == "Shadows") flt(opt.shadows);
        else if (k == "Highlights") flt(opt.highlights);
        else if (k == "Sharpness") flt(opt.sharpness);
        else if (k == "Overlay") bl(opt.overlay);
        else if (k == "NrEnabled") bl(opt.nrEnabled);
    }
    LogMsg("Reloaded capture_live.ini (preset=" + opt.preset + ")");
}

Options ParseArgs(int argc, wchar_t** argv) {
    Options opt;
    ApplyPreset(opt, "3d_anime");
    for (int i = 1; i < argc; ++i) {
        std::string a = WideToUtf8(argv[i]);
        auto nextStr = [&]() -> std::string {
            return (i + 1 < argc) ? WideToUtf8(argv[++i]) : std::string{};
        };
        if (a == "--self-test") opt.selfTest = true;
        else if (a == "--self-test-wgc") { opt.selfTestWgc = true; opt.monitorCapture = true; }
        else if (a == "--monitor") opt.monitorCapture = true;
        else if (a == "--preset") ApplyPreset(opt, nextStr());
        else if (a == "--hwnd") {
            std::string s = nextStr();
            try { opt.targetHwnd = reinterpret_cast<HWND>(std::stoull(s, nullptr, 0)); } catch (...) {}
        }
        else if (a == "--model") opt.networkModel = static_cast<uint32_t>(std::stoul(nextStr()));
        else if (a == "--height") opt.inputHeight = static_cast<uint32_t>(std::stoul(nextStr()));
        else if (a == "--skin") opt.skinStructure = std::stof(nextStr());
        else if (a == "--skin-lift") opt.skinLift = std::stof(nextStr());
        else if (a == "--reuse") opt.frameReuse = (nextStr() != "0");
        else if (a == "--figurine") opt.figurineEnabled = (nextStr() != "0");
        else if (a == "--overlay") opt.overlay = (nextStr() != "0");
        else if (a == "--exposure") opt.exposureEv = std::stof(nextStr());
        else if (a == "--contrast") opt.contrast = std::stof(nextStr());
        else if (a == "--saturation") opt.saturation = std::stof(nextStr());
        else if (a == "--vibrance") opt.vibrance = std::stof(nextStr());
        else if (a == "--temp") opt.temperatureK = std::stof(nextStr());
        else if (a == "--sharpness") opt.sharpness = std::stof(nextStr());
        else if (a == "--tone-curve") opt.figurineToneCurve = static_cast<uint32_t>(std::stoul(nextStr()));
        else if (a == "--share-code") ApplyShareCode(opt, nextStr());
    }
    return opt;
}

// -----------------------------------------------------------------------------
// D3D12 Compute Pipelines: BgraToRgbaCS & BlitPipeline
// -----------------------------------------------------------------------------
struct BgraToRgbaPipeline {
    ComPtr<ID3D12RootSignature> rs;
    ComPtr<ID3D12PipelineState> pso;
    ComPtr<ID3D12DescriptorHeap> heap;
    UINT descSize = 0;

    bool Init(ID3D12Device* dev) {
        static const char* kHlsl = R"(
Texture2D<float4> gSrc : register(t0);
RWTexture2D<unorm float4> gDst : register(u0);
[numthreads(8,8,1)]
void main(uint3 tid : SV_DispatchThreadID) {
    uint w, h;
    gSrc.GetDimensions(w, h);
    if (tid.x >= w || tid.y >= h) return;
    gDst[tid.xy] = gSrc.Load(int3(tid.xy, 0));
}
)";
        ComPtr<ID3DBlob> cs, err;
        HRESULT hr = D3DCompile(kHlsl, std::strlen(kHlsl), "BgraToRgbaCS", nullptr, nullptr, "main", "cs_5_0", 0, 0, &cs, &err);
        if (FAILED(hr)) {
            LogMsg("BgraToRgbaCS compile failed: " + HexHr(hr));
            return false;
        }
        D3D12_DESCRIPTOR_RANGE ranges[2]{};
        ranges[0].RangeType = D3D12_DESCRIPTOR_RANGE_TYPE_SRV;
        ranges[0].NumDescriptors = 1;
        ranges[0].BaseShaderRegister = 0;
        ranges[1].RangeType = D3D12_DESCRIPTOR_RANGE_TYPE_UAV;
        ranges[1].NumDescriptors = 1;
        ranges[1].BaseShaderRegister = 0;

        D3D12_ROOT_PARAMETER params[2]{};
        params[0].ParameterType = D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE;
        params[0].DescriptorTable.NumDescriptorRanges = 1;
        params[0].DescriptorTable.pDescriptorRanges = &ranges[0];
        params[1].ParameterType = D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE;
        params[1].DescriptorTable.NumDescriptorRanges = 1;
        params[1].DescriptorTable.pDescriptorRanges = &ranges[1];

        D3D12_ROOT_SIGNATURE_DESC rsd{};
        rsd.NumParameters = 2;
        rsd.pParameters = params;
        ComPtr<ID3DBlob> rsBlob;
        hr = D3D12SerializeRootSignature(&rsd, D3D_ROOT_SIGNATURE_VERSION_1, &rsBlob, &err);
        if (FAILED(hr)) return false;
        hr = dev->CreateRootSignature(0, rsBlob->GetBufferPointer(), rsBlob->GetBufferSize(), IID_PPV_ARGS(&rs));
        if (FAILED(hr)) return false;

        D3D12_COMPUTE_PIPELINE_STATE_DESC psoDesc{};
        psoDesc.pRootSignature = rs.Get();
        psoDesc.CS = { cs->GetBufferPointer(), cs->GetBufferSize() };
        hr = dev->CreateComputePipelineState(&psoDesc, IID_PPV_ARGS(&pso));
        if (FAILED(hr)) return false;

        D3D12_DESCRIPTOR_HEAP_DESC hd{};
        hd.NumDescriptors = 2;
        hd.Type = D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV;
        hd.Flags = D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE;
        hr = dev->CreateDescriptorHeap(&hd, IID_PPV_ARGS(&heap));
        if (FAILED(hr)) return false;
        descSize = dev->GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV);
        return true;
    }

    void Record(ID3D12Device* dev, ID3D12GraphicsCommandList* list,
                ID3D12Resource* srcBgra, ID3D12Resource* dstRgba, uint32_t w, uint32_t h) {
        auto cpu = heap->GetCPUDescriptorHandleForHeapStart();
        D3D12_SHADER_RESOURCE_VIEW_DESC srv{};
        srv.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
        srv.ViewDimension = D3D12_SRV_DIMENSION_TEXTURE2D;
        srv.Shader4ComponentMapping = D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING;
        srv.Texture2D.MipLevels = 1;
        dev->CreateShaderResourceView(srcBgra, &srv, cpu);

        D3D12_CPU_DESCRIPTOR_HANDLE uavCpu{ cpu.ptr + descSize };
        D3D12_UNORDERED_ACCESS_VIEW_DESC uav{};
        uav.Format = DXGI_FORMAT_R8G8B8A8_UNORM;
        uav.ViewDimension = D3D12_UAV_DIMENSION_TEXTURE2D;
        dev->CreateUnorderedAccessView(dstRgba, nullptr, &uav, uavCpu);

        ID3D12DescriptorHeap* heaps[] = { heap.Get() };
        list->SetDescriptorHeaps(1, heaps);
        list->SetComputeRootSignature(rs.Get());
        list->SetPipelineState(pso.Get());
        auto gpu = heap->GetGPUDescriptorHandleForHeapStart();
        list->SetComputeRootDescriptorTable(0, gpu);
        list->SetComputeRootDescriptorTable(1, D3D12_GPU_DESCRIPTOR_HANDLE{ gpu.ptr + descSize });
        list->Dispatch((w + 7) / 8, (h + 7) / 8, 1);
    }
};

struct BlitPipeline {
    ComPtr<ID3D12RootSignature> rs;
    ComPtr<ID3D12PipelineState> pso;
    ComPtr<ID3D12DescriptorHeap> heap;
    UINT descSize = 0;

    bool Init(ID3D12Device* dev) {
        static const char* kHlsl = R"(
Texture2D<float4> gSrcA : register(t0);
Texture2D<float4> gSrcB : register(t1);
RWTexture2D<unorm float4> gDst : register(u0);
cbuffer Params : register(b0) {
    uint dstW;
    uint dstH;
    uint splitMode;
    uint pad0;
};
[numthreads(8,8,1)]
void main(uint3 tid : SV_DispatchThreadID) {
    if (tid.x >= dstW || tid.y >= dstH) return;
    uint sw, sh;
    gSrcA.GetDimensions(sw, sh);
    uint sx = min(sw - 1, (tid.x * sw) / max(1u, dstW));
    uint sy = min(sh - 1, (tid.y * sh) / max(1u, dstH));
    float4 c = gSrcA.Load(int3(sx, sy, 0));
    if (splitMode != 0 && tid.x < dstW / 2) {
        c = gSrcB.Load(int3(sx, sy, 0));
    }
    if (splitMode != 0 && abs(int(tid.x) - int(dstW / 2)) <= 1) {
        c = float4(0.2, 0.85, 1.0, 1.0);
    }
    gDst[tid.xy] = float4(c.rgb, 1.0);
}
)";
        ComPtr<ID3DBlob> cs, err;
        HRESULT hr = D3DCompile(kHlsl, std::strlen(kHlsl), "BlitCS", nullptr, nullptr, "main", "cs_5_0", 0, 0, &cs, &err);
        if (FAILED(hr)) {
            LogMsg("BlitCS compile failed: " + HexHr(hr));
            return false;
        }
        D3D12_DESCRIPTOR_RANGE ranges[2]{};
        ranges[0].RangeType = D3D12_DESCRIPTOR_RANGE_TYPE_SRV;
        ranges[0].NumDescriptors = 2;
        ranges[0].BaseShaderRegister = 0;
        ranges[1].RangeType = D3D12_DESCRIPTOR_RANGE_TYPE_UAV;
        ranges[1].NumDescriptors = 1;
        ranges[1].BaseShaderRegister = 0;

        D3D12_ROOT_PARAMETER params[3]{};
        params[0].ParameterType = D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE;
        params[0].DescriptorTable.NumDescriptorRanges = 1;
        params[0].DescriptorTable.pDescriptorRanges = &ranges[0];
        params[1].ParameterType = D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE;
        params[1].DescriptorTable.NumDescriptorRanges = 1;
        params[1].DescriptorTable.pDescriptorRanges = &ranges[1];
        params[2].ParameterType = D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS;
        params[2].Constants.Num32BitValues = 4;
        params[2].Constants.ShaderRegister = 0;

        D3D12_ROOT_SIGNATURE_DESC rsd{};
        rsd.NumParameters = 3;
        rsd.pParameters = params;
        ComPtr<ID3DBlob> rsBlob;
        hr = D3D12SerializeRootSignature(&rsd, D3D_ROOT_SIGNATURE_VERSION_1, &rsBlob, &err);
        if (FAILED(hr)) return false;
        hr = dev->CreateRootSignature(0, rsBlob->GetBufferPointer(), rsBlob->GetBufferSize(), IID_PPV_ARGS(&rs));
        if (FAILED(hr)) return false;

        D3D12_COMPUTE_PIPELINE_STATE_DESC psoDesc{};
        psoDesc.pRootSignature = rs.Get();
        psoDesc.CS = { cs->GetBufferPointer(), cs->GetBufferSize() };
        hr = dev->CreateComputePipelineState(&psoDesc, IID_PPV_ARGS(&pso));
        if (FAILED(hr)) return false;

        D3D12_DESCRIPTOR_HEAP_DESC hd{};
        hd.NumDescriptors = 3;
        hd.Type = D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV;
        hd.Flags = D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE;
        hr = dev->CreateDescriptorHeap(&hd, IID_PPV_ARGS(&heap));
        if (FAILED(hr)) return false;
        descSize = dev->GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV);
        return true;
    }

    void RecordBlit(ID3D12Device* dev, ID3D12GraphicsCommandList* list,
                    ID3D12Resource* srcMain, ID3D12Resource* srcOrig,
                    ID3D12Resource* dstBlitTex, DXGI_FORMAT srcFmt,
                    uint32_t dstW, uint32_t dstH, bool splitMode) {
        auto cpu = heap->GetCPUDescriptorHandleForHeapStart();
        D3D12_SHADER_RESOURCE_VIEW_DESC srv{};
        srv.Format = srcFmt;
        srv.ViewDimension = D3D12_SRV_DIMENSION_TEXTURE2D;
        srv.Shader4ComponentMapping = D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING;
        srv.Texture2D.MipLevels = 1;
        dev->CreateShaderResourceView(srcMain, &srv, cpu);
        dev->CreateShaderResourceView(srcOrig ? srcOrig : srcMain, &srv, D3D12_CPU_DESCRIPTOR_HANDLE{ cpu.ptr + descSize });

        D3D12_UNORDERED_ACCESS_VIEW_DESC uav{};
        uav.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
        uav.ViewDimension = D3D12_UAV_DIMENSION_TEXTURE2D;
        dev->CreateUnorderedAccessView(dstBlitTex, nullptr, &uav, D3D12_CPU_DESCRIPTOR_HANDLE{ cpu.ptr + descSize * 2 });

        ID3D12DescriptorHeap* heaps[] = { heap.Get() };
        list->SetDescriptorHeaps(1, heaps);
        list->SetComputeRootSignature(rs.Get());
        list->SetPipelineState(pso.Get());
        auto gpu = heap->GetGPUDescriptorHandleForHeapStart();
        list->SetComputeRootDescriptorTable(0, gpu);
        list->SetComputeRootDescriptorTable(1, D3D12_GPU_DESCRIPTOR_HANDLE{ gpu.ptr + descSize * 2 });
        uint32_t cb[4] = { dstW, dstH, splitMode ? 1u : 0u, 0u };
        list->SetComputeRoot32BitConstants(2, 4, cb, 0);
        list->Dispatch((dstW + 7) / 8, (dstH + 7) / 8, 1);
    }
};

// -----------------------------------------------------------------------------
// NR Session (D3D12 + D3D11On12 + IntelInputAdapter + BlitPipeline)
// -----------------------------------------------------------------------------
struct NrSession {
    ComPtr<ID3D12Device> dev;
    ComPtr<ID3D12CommandQueue> queue;
    ComPtr<ID3D12CommandAllocator> alloc;
    ComPtr<ID3D12GraphicsCommandList> list;
    ComPtr<ID3D12Fence> fence;
    HANDLE fenceEvent = nullptr;
    UINT64 fenceVal = 0;

    ComPtr<ID3D11Device> d3d11;
    ComPtr<ID3D11DeviceContext> d3d11Ctx;
    ComPtr<ID3D11Query> copyEventQuery;

    ComPtr<IDXGISwapChain3> sc;
    ComPtr<ID3D12Resource> bb[2];
    ComPtr<ID3D12Resource> blitTex;
    uint32_t winW = 1280, winH = 720;

    ComPtr<ID3D12Resource> d3d12Input;     // B8G8R8A8_UNORM (COMMON <-> NON_PIXEL_SHADER_RESOURCE, NT shared)
    ComPtr<ID3D11Texture2D> sharedTex11;   // B8G8R8A8_UNORM (D3D11_RESOURCE_MISC_SHARED | D3D11_RESOURCE_MISC_SHARED_NTHANDLE)
    ComPtr<ID3D12Resource> rgbaInput;      // R8G8B8A8_UNORM (UNORDERED_ACCESS)
    ComPtr<ID3D12Resource> nrOutput;       // R32G32B32A32_FLOAT (UNORDERED_ACCESS)
    ComPtr<ID3D12Resource> nrOutDest;      // R8G8B8A8_UNORM (NON_PIXEL_SHADER_RESOURCE)
    ComPtr<ID3D12Resource> commitTex;      // 2x1 R32G32B32A32_FLOAT (UNORDERED_ACCESS)
    uint32_t capW = 0, capH = 0;

    BgraToRgbaPipeline bgraToRgba;
    BlitPipeline blit;
    nrb::IntelInputShaders shaders;
    nrb::IntelInputAdapter adapter;
    DlssNr::Backend::Intel::Runtime nrRuntime;
    uint64_t nrFrameId = 0;
    uint32_t attachedModel = 99;
    bool adapterReady = false;
    bool deviceRemovedLogged = false;

    ~NrSession() { Shutdown(); }

    void WaitGpu() {
        if (!queue || !fence || !fenceEvent) return;
        ++fenceVal;
        if (SUCCEEDED(queue->Signal(fence.Get(), fenceVal))) {
            if (fence->GetCompletedValue() < fenceVal) {
                fence->SetEventOnCompletion(fenceVal, fenceEvent);
                WaitForSingleObject(fenceEvent, 2000);
            }
        }
    }

    void Shutdown() {
        WaitGpu();
        nrRuntime.Shutdown();
        attachedModel = 99;
        sharedTex11.Reset();
        d3d12Input.Reset();
        copyEventQuery.Reset();
        rgbaInput.Reset();
        nrOutput.Reset();
        nrOutDest.Reset();
        commitTex.Reset();
        blitTex.Reset();
        bb[0].Reset();
        bb[1].Reset();
        sc.Reset();
        if (fenceEvent) {
            CloseHandle(fenceEvent);
            fenceEvent = nullptr;
        }
    }

    bool InitDevice(HWND hwnd, uint32_t w, uint32_t h) {
        winW = std::max(64u, w);
        winH = std::max(64u, h);

        ComPtr<IDXGIFactory4> factory;
        HRESULT hr = CreateDXGIFactory1(IID_PPV_ARGS(&factory));
        if (FAILED(hr)) { LogMsg("CreateDXGIFactory1 failed: " + HexHr(hr)); return false; }

        ComPtr<IDXGIAdapter1> chosen;
        for (UINT i = 0; factory->EnumAdapters1(i, &chosen) != DXGI_ERROR_NOT_FOUND; ++i) {
            DXGI_ADAPTER_DESC1 desc{};
            chosen->GetDesc1(&desc);
            if (desc.Flags & DXGI_ADAPTER_FLAG_SOFTWARE) { chosen.Reset(); continue; }
            if (SUCCEEDED(D3D12CreateDevice(chosen.Get(), D3D_FEATURE_LEVEL_11_0, IID_PPV_ARGS(&dev)))) {
                LogMsg("Using GPU: " + WideToUtf8(desc.Description));
                break;
            }
            chosen.Reset();
        }
        if (!dev) {
            hr = D3D12CreateDevice(nullptr, D3D_FEATURE_LEVEL_11_0, IID_PPV_ARGS(&dev));
            if (FAILED(hr)) { LogMsg("D3D12CreateDevice failed: " + HexHr(hr)); return false; }
        }

        D3D12_COMMAND_QUEUE_DESC qd{};
        qd.Type = D3D12_COMMAND_LIST_TYPE_DIRECT;
        hr = dev->CreateCommandQueue(&qd, IID_PPV_ARGS(&queue));
        if (FAILED(hr)) return false;

        hr = dev->CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT, IID_PPV_ARGS(&alloc));
        if (FAILED(hr)) return false;
        hr = dev->CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, alloc.Get(), nullptr, IID_PPV_ARGS(&list));
        if (FAILED(hr)) return false;
        list->Close();

        hr = dev->CreateFence(0, D3D12_FENCE_FLAG_NONE, IID_PPV_ARGS(&fence));
        if (FAILED(hr)) return false;
        fenceEvent = CreateEventW(nullptr, FALSE, FALSE, nullptr);

        D3D_FEATURE_LEVEL fl = D3D_FEATURE_LEVEL_11_0;
        hr = D3D11CreateDevice(
            chosen.Get(),
            chosen ? D3D_DRIVER_TYPE_UNKNOWN : D3D_DRIVER_TYPE_HARDWARE,
            nullptr,
            D3D11_CREATE_DEVICE_BGRA_SUPPORT,
            &fl, 1, D3D11_SDK_VERSION,
            &d3d11, nullptr, &d3d11Ctx);
        if (FAILED(hr)) { LogMsg("D3D11CreateDevice failed: " + HexHr(hr)); return false; }
        ComPtr<ID3D10Multithread> mt;
        if (SUCCEEDED(d3d11.As(&mt)) && mt) {
            mt->SetMultithreadProtected(TRUE);
        }
        D3D11_QUERY_DESC qd11{ D3D11_QUERY_EVENT, 0 };
        hr = d3d11->CreateQuery(&qd11, &copyEventQuery);
        if (FAILED(hr)) { LogMsg("CreateQuery failed: " + HexHr(hr)); return false; }

        if (!bgraToRgba.Init(dev.Get())) return false;
        if (!blit.Init(dev.Get())) return false;
        std::filesystem::path hlslPath = std::filesystem::path(GetExeDir()) / L"nr_input_adapter.hlsl";
        if (!std::filesystem::exists(hlslPath)) {
            auto alt = std::filesystem::path(GetExeDir()) / L"payload" / L"nr_input_adapter.hlsl";
            if (std::filesystem::exists(alt)) hlslPath = alt;
        }
        adapterReady = shaders.Ensure(dev.Get(), hlslPath.wstring());
        LogMsg(std::string("IntelInputShaders Ensure: ") + (adapterReady ? "OK" : ("FAILED: " + shaders.error)));

        if (hwnd) {
            DXGI_SWAP_CHAIN_DESC1 scd{};
            scd.Width = winW;
            scd.Height = winH;
            scd.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
            scd.SampleDesc.Count = 1;
            scd.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
            scd.BufferCount = 2;
            scd.SwapEffect = DXGI_SWAP_EFFECT_FLIP_DISCARD;
            ComPtr<IDXGISwapChain1> sc1;
            hr = factory->CreateSwapChainForHwnd(queue.Get(), hwnd, &scd, nullptr, nullptr, &sc1);
            if (FAILED(hr)) { LogMsg("CreateSwapChainForHwnd failed: " + HexHr(hr)); return false; }
            factory->MakeWindowAssociation(hwnd, DXGI_MWA_NO_ALT_ENTER);
            sc1.As(&sc);
            if (!AcquireBackbuffers()) return false;
        }
        return true;
    }

    bool EnsureNrModel(uint32_t model) {
        if (attachedModel == model && nrRuntime.Attached()) return true;
        WaitGpu();
        nrRuntime.Shutdown();
        attachedModel = 99;
        nrFrameId = 0;
        std::wstring modelDir = ResolveModelDir(model);
        int rc = nrRuntime.Attach(dev.Get(), modelDir, L"");
        if (rc == 0 && nrRuntime.Attached()) {
            attachedModel = model;
            LogMsg(std::string("nrvk_bridge attached model=") + (model == 0 ? "small" : "full") +
                " dir=" + WideToUtf8(modelDir));
            return true;
        }
        LogMsg("nrvk_bridge attach failed rc=" + std::to_string(rc) + " err=" + nrRuntime.LastError() +
            " dir=" + WideToUtf8(modelDir));
        return false;
    }

    bool AcquireBackbuffers() {
        for (int i = 0; i < 2; ++i) {
            bb[i].Reset();
            if (FAILED(sc->GetBuffer(i, IID_PPV_ARGS(&bb[i])))) return false;
        }
        blitTex.Reset();
        D3D12_HEAP_PROPERTIES hp{ D3D12_HEAP_TYPE_DEFAULT };
        D3D12_RESOURCE_DESC rd{};
        rd.Dimension = D3D12_RESOURCE_DIMENSION_TEXTURE2D;
        rd.Width = winW;
        rd.Height = winH;
        rd.DepthOrArraySize = 1;
        rd.MipLevels = 1;
        rd.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
        rd.SampleDesc.Count = 1;
        rd.Flags = D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS;
        HRESULT hr = dev->CreateCommittedResource(&hp, D3D12_HEAP_FLAG_NONE, &rd,
            D3D12_RESOURCE_STATE_UNORDERED_ACCESS, nullptr, IID_PPV_ARGS(&blitTex));
        if (FAILED(hr)) { LogMsg("Create blitTex failed: " + HexHr(hr)); return false; }
        return true;
    }

    void ResizeSwapChain(uint32_t w, uint32_t h) {
        if (!sc || w < 64 || h < 64) return;
        if (w == winW && h == winH) return;
        WaitGpu();
        bb[0].Reset();
        bb[1].Reset();
        blitTex.Reset();
        winW = w;
        winH = h;
        HRESULT hr = sc->ResizeBuffers(2, winW, winH, DXGI_FORMAT_B8G8R8A8_UNORM, 0);
        if (SUCCEEDED(hr)) AcquireBackbuffers();
        else LogMsg("ResizeBuffers failed: " + HexHr(hr));
    }

    bool EnsureCaptureTextures(uint32_t w, uint32_t h) {
        if (w == capW && h == capH && d3d12Input && sharedTex11 && rgbaInput && nrOutput && nrOutDest && commitTex) return true;
        WaitGpu();
        sharedTex11.Reset();
        d3d12Input.Reset();
        rgbaInput.Reset();
        nrOutput.Reset();
        nrOutDest.Reset();
        commitTex.Reset();
        capW = w;
        capH = h;

        D3D11_TEXTURE2D_DESC td11{};
        td11.Width = w;
        td11.Height = h;
        td11.MipLevels = 1;
        td11.ArraySize = 1;
        td11.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
        td11.SampleDesc.Count = 1;
        td11.Usage = D3D11_USAGE_DEFAULT;
        td11.BindFlags = D3D11_BIND_SHADER_RESOURCE | D3D11_BIND_RENDER_TARGET;
        td11.MiscFlags = D3D11_RESOURCE_MISC_SHARED | D3D11_RESOURCE_MISC_SHARED_NTHANDLE;
        HRESULT hr = d3d11->CreateTexture2D(&td11, nullptr, &sharedTex11);
        if (FAILED(hr)) { LogMsg("Create sharedTex11 failed: " + HexHr(hr)); return false; }

        ComPtr<IDXGIResource1> dxgiRes;
        hr = sharedTex11.As(&dxgiRes);
        if (FAILED(hr)) { LogMsg("Query IDXGIResource1 failed: " + HexHr(hr)); return false; }
        HANDLE hShared = nullptr;
        hr = dxgiRes->CreateSharedHandle(nullptr, DXGI_SHARED_RESOURCE_READ | DXGI_SHARED_RESOURCE_WRITE, nullptr, &hShared);
        if (FAILED(hr) || !hShared) { LogMsg("CreateSharedHandle failed: " + HexHr(hr)); return false; }
        hr = dev->OpenSharedHandle(hShared, IID_PPV_ARGS(&d3d12Input));
        CloseHandle(hShared);
        if (FAILED(hr)) { LogMsg("D3D12 OpenSharedHandle failed: " + HexHr(hr)); return false; }

        D3D12_HEAP_PROPERTIES hp{ D3D12_HEAP_TYPE_DEFAULT };
        D3D12_RESOURCE_DESC rd{};
        rd.Dimension = D3D12_RESOURCE_DIMENSION_TEXTURE2D;
        rd.Width = w;
        rd.Height = h;
        rd.DepthOrArraySize = 1;
        rd.MipLevels = 1;
        rd.SampleDesc.Count = 1;

        rd.Format = DXGI_FORMAT_R8G8B8A8_UNORM;
        rd.Flags = D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS;
        hr = dev->CreateCommittedResource(&hp, D3D12_HEAP_FLAG_NONE, &rd,
            D3D12_RESOURCE_STATE_UNORDERED_ACCESS, nullptr, IID_PPV_ARGS(&rgbaInput));
        if (FAILED(hr)) { LogMsg("Create rgbaInput failed: " + HexHr(hr)); return false; }

        hr = dev->CreateCommittedResource(&hp, D3D12_HEAP_FLAG_NONE, &rd,
            D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE, nullptr, IID_PPV_ARGS(&nrOutDest));
        if (FAILED(hr)) { LogMsg("Create nrOutDest failed: " + HexHr(hr)); return false; }

        rd.Format = DXGI_FORMAT_R32G32B32A32_FLOAT;
        hr = dev->CreateCommittedResource(&hp, D3D12_HEAP_FLAG_NONE, &rd,
            D3D12_RESOURCE_STATE_UNORDERED_ACCESS, nullptr, IID_PPV_ARGS(&nrOutput));
        if (FAILED(hr)) { LogMsg("Create nrOutput failed: " + HexHr(hr)); return false; }

        D3D12_RESOURCE_DESC cd = rd;
        cd.Width = 2; cd.Height = 1;
        hr = dev->CreateCommittedResource(&hp, D3D12_HEAP_FLAG_NONE, &cd,
            D3D12_RESOURCE_STATE_UNORDERED_ACCESS, nullptr, IID_PPV_ARGS(&commitTex));
        if (FAILED(hr)) { LogMsg("Create commitTex failed: " + HexHr(hr)); return false; }

        if (adapterReady) {
            nrb::IntelInputConstants ic{};
            ic.width = w; ic.height = h;
            ic.sourceWidth = w; ic.sourceHeight = h;
            ic.encoding = 3; // SDR sRGB
            ic.divisor = 1.0f;
            ic.exposureScale = 1.0f;
            ic.preExposure = 1.0f;
            ic.strength = 1.0f;
            ic.extrapolation = 1.0f;
            ic.shadowRange = 0.15f;
            ic.hdrKnee = 1.2f;
            ic.chromaClamp = 1.0f;
            ic.inputGain = 1.0f;
            ic.lookDarken = 1.0f;
            ic.governor = 3;
            ic.grade[14] = 1.0f;
            ic.grade[15] = 1.0f;
            if (!adapter.Initialize(&shaders, rgbaInput.Get(), nullptr, nullptr, nullptr,
                    DXGI_FORMAT_R32_FLOAT, nrOutDest.Get(), commitTex.Get(), ic)) {
                LogMsg("IntelInputAdapter::Initialize failed for " + std::to_string(w) + "x" + std::to_string(h));
                adapterReady = false;
            }
        }

        LogMsg("Allocated capture textures: " + std::to_string(w) + "x" + std::to_string(h));
        return true;
    }

    std::array<float, 16> BuildGradeArray(const Options& opt) const {
        float tempNorm = (opt.temperatureK - 6500.0f) / 3500.0f;
        return {
            opt.colorStrength,
            opt.detailStrength,
            opt.highlightGuard,
            opt.exposureEv,
            opt.shadows,
            opt.midtones,
            opt.highlights,
            opt.blacks,
            opt.whites,
            opt.contrast,
            opt.saturation,
            opt.vibrance,
            tempNorm,
            opt.tint,
            static_cast<float>(opt.gradingMode),
            opt.lookBrighten
        };
    }

    void Barrier(ID3D12Resource* res, D3D12_RESOURCE_STATES before, D3D12_RESOURCE_STATES after) {
        if (before == after) return;
        D3D12_RESOURCE_BARRIER b{};
        b.Type = D3D12_RESOURCE_BARRIER_TYPE_TRANSITION;
        b.Transition.pResource = res;
        b.Transition.StateBefore = before;
        b.Transition.StateAfter = after;
        b.Transition.Subresource = D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES;
        list->ResourceBarrier(1, &b);
    }

    bool ProcessAndPresent(ID3D11Texture2D* wgcTex11, uint32_t w, uint32_t h, const Options& opt) {
        if (FAILED(dev->GetDeviceRemovedReason())) {
            if (!deviceRemovedLogged) {
                LogMsg("DeviceRemoved detected! reason=" + HexHr(dev->GetDeviceRemovedReason()));
                deviceRemovedLogged = true;
            }
            return false;
        }
        if (!EnsureCaptureTextures(w, h)) return false;

        // 1. Copy WGC BGRA texture into native D3D11 shared texture and wait for D3D11 copy completion
        D3D11_TEXTURE2D_DESC srcDesc{};
        wgcTex11->GetDesc(&srcDesc);
        uint32_t copyW = std::min({ w, srcDesc.Width, capW });
        uint32_t copyH = std::min({ h, srcDesc.Height, capH });
        if (copyW == 0 || copyH == 0) return false;
        D3D11_BOX box{ 0, 0, 0, copyW, copyH, 1 };
        d3d11Ctx->CopySubresourceRegion(sharedTex11.Get(), 0, 0, 0, 0, wgcTex11, 0, &box);
        d3d11Ctx->End(copyEventQuery.Get());
        d3d11Ctx->Flush();
        for (int spin = 0; spin < 2000; ++spin) {
            HRESULT qhr = d3d11Ctx->GetData(copyEventQuery.Get(), nullptr, 0, 0);
            if (qhr == S_OK) break;
            if (qhr != S_FALSE) break;
            SwitchToThread();
        }

        // 2. D3D12 Pass 1: BgraToRgba + RecordPrepare
        alloc->Reset();
        list->Reset(alloc.Get(), nullptr);

        Barrier(d3d12Input.Get(), D3D12_RESOURCE_STATE_COMMON, D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE);
        bgraToRgba.Record(dev.Get(), list.Get(), d3d12Input.Get(), rgbaInput.Get(), capW, capH);
        Barrier(d3d12Input.Get(), D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE, D3D12_RESOURCE_STATE_COMMON);
        Barrier(rgbaInput.Get(), D3D12_RESOURCE_STATE_UNORDERED_ACCESS, D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE);

        ID3D12Resource* finalSrc = rgbaInput.Get();
        NRB_Result nrbRes{};
        bool usedNeural = false;

        if (opt.nrEnabled && adapterReady) {
            EnsureNrModel(opt.networkModel);
            Barrier(adapter.proxy_color(), D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE, D3D12_RESOURCE_STATE_UNORDERED_ACCESS);
            Barrier(adapter.nr_motion(), D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE, D3D12_RESOURCE_STATE_UNORDERED_ACCESS);
            adapter.RecordPrepare(list.Get(),
                D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE,
                D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE,
                D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE,
                D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE);
            list->Close();
            ID3D12CommandList* prepLists[] = { list.Get() };
            queue->ExecuteCommandLists(1, prepLists);
            WaitGpu();

            ID3D12Resource* neuralRes = adapter.proxy_color();
            if (nrRuntime.Attached()) {
                NRB_Frame nf{};
                nf.abi_size = sizeof(NRB_Frame);
                nf.route = NRB_ROUTE_DLSS;
                nf.route_evidence = NRB_EVIDENCE_GAME_NGX;
                nf.device = dev.Get();
                nf.queue = queue.Get();
                nf.command_list = nullptr;
                nf.color = adapter.proxy_color();
                nf.motion = adapter.nr_motion();
                nf.depth = adapter.nr_depth();
                nf.render_width = capW;
                nf.render_height = capH;
                nf.output_width = capW;
                nf.output_height = capH;
                nf.motion_scale_x = 0.0f;
                nf.motion_scale_y = 0.0f;
                nf.motion_scale_origin = NRB_MV_DLSS_NGX;
                nf.low_resolution_motion = 1u;
                nf.pre_exposure = 1.0f;
                nf.exposure_scale = 1.0f;
                nf.frame_id = ++nrFrameId;
                nf.reset_history = 1u;
                nf.controls.abi_size = sizeof(NRB_Controls);
                nf.controls.enabled = 1u;
                nf.controls.input_height = opt.inputHeight;
                nf.controls.style = opt.style;
                nf.controls.history = NRB_HISTORY_RESET;
                nf.controls.graph_replay = 1u;
                nf.controls.skin_structure_enabled = opt.skinEnabled ? 1u : 0u;
                nf.controls.display_strength = 1.0f;
                nf.controls.model_intensity = opt.intensity;
                nf.controls.local_tone = 1.0f;
                nf.controls.local_structure = 1.0f;
                nf.controls.skin_structure = opt.skinEnabled ? opt.skinStructure : -1.0f;
                nf.control_epoch = 1;

                int rc = nrRuntime.Process(nf, nrbRes);
                if (nrFrameId <= 3) {
                    LogMsg("nrRuntime.Process frame=" + std::to_string(nrFrameId) + " rc=" + std::to_string(rc) +
                        " color=" + (nrbRes.color ? "OK" : "NULL"));
                }
                if (rc == 0 && nrbRes.color) {
                    if (nrbRes.ready_fence && nrbRes.ready_value > 0) {
                        queue->Wait(nrbRes.ready_fence, nrbRes.ready_value);
                    }
                    neuralRes = nrbRes.color;
                    usedNeural = true;
                }
            }

            alloc->Reset();
            list->Reset(alloc.Get(), nullptr);
            auto grade = BuildGradeArray(opt);
            bool ok = adapter.RecordComposite(
                list.Get(), neuralRes, D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE,
                opt.shadowHold, 1.2f, opt.style, opt.intensity, grade,
                opt.lookDarken, 0.0f, 0.0f, opt.sharpness,
                opt.fastPasses, opt.fastPassesFine, opt.fastPassesHaloLimit,
                true, opt.colourLimit, opt.hdrProtect, true, false,
                opt.skinDetail, opt.skinColour, opt.envDetail, opt.envColour, false, nullptr,
                opt.skinStructure, opt.skinLift,
                opt.figurineEnabled, opt.figurineAo, opt.figurineClarity,
                opt.figurineBloom, opt.figurineToneCurve, opt.figurineCurveStrength);
            if (ok) {
                finalSrc = nrOutDest.Get();
            }
        }

        // Blit into internal UAV blitTex, then CopyResource to swapchain backbuffer
        UINT idx = sc->GetCurrentBackBufferIndex();
        blit.RecordBlit(dev.Get(), list.Get(), finalSrc, rgbaInput.Get(), blitTex.Get(),
            DXGI_FORMAT_R8G8B8A8_UNORM, winW, winH, opt.splitView);

        Barrier(rgbaInput.Get(), D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE, D3D12_RESOURCE_STATE_UNORDERED_ACCESS);
        Barrier(blitTex.Get(), D3D12_RESOURCE_STATE_UNORDERED_ACCESS, D3D12_RESOURCE_STATE_COPY_SOURCE);
        Barrier(bb[idx].Get(), D3D12_RESOURCE_STATE_PRESENT, D3D12_RESOURCE_STATE_COPY_DEST);

        list->CopyResource(bb[idx].Get(), blitTex.Get());

        Barrier(bb[idx].Get(), D3D12_RESOURCE_STATE_COPY_DEST, D3D12_RESOURCE_STATE_PRESENT);
        Barrier(blitTex.Get(), D3D12_RESOURCE_STATE_COPY_SOURCE, D3D12_RESOURCE_STATE_UNORDERED_ACCESS);

        list->Close();
        ID3D12CommandList* lists[] = { list.Get() };
        queue->ExecuteCommandLists(1, lists);
        WaitGpu();
        if (usedNeural) {
            nrRuntime.Retire(fence.Get(), fenceVal);
        }

        HRESULT hr = sc->Present(1, 0);
        if (FAILED(hr)) {
            LogMsg("Present failed: " + HexHr(hr) + " removed=" + HexHr(dev->GetDeviceRemovedReason()));
            return false;
        }
        return true;
    }
};

// -----------------------------------------------------------------------------
// Self-test (--self-test)
// -----------------------------------------------------------------------------
int RunSelfTest() {
    int ok = 0;
    const int total = 6;
    NrSession s;
    if (s.InitDevice(nullptr, 640, 360)) ++ok; // 1. Device + D3D11On12 + Pipelines
    LogMsg("SelfTest step1 ok=" + std::to_string(ok) + " rem=" + HexHr(s.dev ? s.dev->GetDeviceRemovedReason() : E_FAIL));

    // 2. EnsureCaptureTextures
    if (s.EnsureCaptureTextures(640, 360)) ++ok;
    LogMsg("SelfTest step2 ok=" + std::to_string(ok) + " rem=" + HexHr(s.dev ? s.dev->GetDeviceRemovedReason() : E_FAIL));

    // 3. Create synthetic D3D11 BGRA texture + non-UAV D3D12 B8G8R8A8_UNORM target
    D3D11_TEXTURE2D_DESC td{};
    td.Width = 640; td.Height = 360; td.MipLevels = 1; td.ArraySize = 1;
    td.Format = DXGI_FORMAT_B8G8R8A8_UNORM; td.SampleDesc.Count = 1;
    td.Usage = D3D11_USAGE_DEFAULT; td.BindFlags = D3D11_BIND_SHADER_RESOURCE;
    std::vector<uint32_t> pixels(640 * 360, 0xFF336699u);
    D3D11_SUBRESOURCE_DATA initData{ pixels.data(), 640 * 4, 0 };
    ComPtr<ID3D11Texture2D> src11;
    HRESULT hrTex = s.d3d11->CreateTexture2D(&td, &initData, &src11);
    if (SUCCEEDED(hrTex)) ++ok;
    LogMsg("SelfTest step3 hr=" + HexHr(hrTex) + " ok=" + std::to_string(ok));

    D3D12_HEAP_PROPERTIES hp{ D3D12_HEAP_TYPE_DEFAULT };
    D3D12_RESOURCE_DESC rd{};
    rd.Dimension = D3D12_RESOURCE_DIMENSION_TEXTURE2D;
    rd.Width = 640; rd.Height = 360; rd.DepthOrArraySize = 1; rd.MipLevels = 1;
    rd.Format = DXGI_FORMAT_B8G8R8A8_UNORM; rd.SampleDesc.Count = 1;
    ComPtr<ID3D12Resource> fakeBb, fakeBlitTex;
    HRESULT hr1 = s.dev->CreateCommittedResource(&hp, D3D12_HEAP_FLAG_NONE, &rd,
        D3D12_RESOURCE_STATE_PRESENT, nullptr, IID_PPV_ARGS(&fakeBb));
    rd.Flags = D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS;
    HRESULT hr2 = s.dev->CreateCommittedResource(&hp, D3D12_HEAP_FLAG_NONE, &rd,
        D3D12_RESOURCE_STATE_UNORDERED_ACCESS, nullptr, IID_PPV_ARGS(&fakeBlitTex));
    if (SUCCEEDED(hr1) && SUCCEEDED(hr2)) ++ok;
    LogMsg("SelfTest step4 hr1=" + HexHr(hr1) + " hr2=" + HexHr(hr2) + " ok=" + std::to_string(ok) + " rem=" + HexHr(s.dev->GetDeviceRemovedReason()));

    // 4. Exercise 3 consecutive frames: D3D11On12 + BgraToRgbaCS + IntelInputAdapter + BlitPipeline + CopyResource
    if (ok == 4) {
        Options opt;
        ApplyPreset(opt, "3d_anime");
        auto grade = s.BuildGradeArray(opt);
        s.EnsureNrModel(1);
        bool allFramesOk = true;
        for (int frameIdx = 0; frameIdx < 3 && allFramesOk; ++frameIdx) {
            s.d3d11Ctx->CopyResource(s.sharedTex11.Get(), src11.Get());
            s.d3d11Ctx->End(s.copyEventQuery.Get());
            s.d3d11Ctx->Flush();
            for (int spin = 0; spin < 2000; ++spin) {
                if (s.d3d11Ctx->GetData(s.copyEventQuery.Get(), nullptr, 0, 0) != S_FALSE) break;
                SwitchToThread();
            }

            s.alloc->Reset();
            s.list->Reset(s.alloc.Get(), nullptr);
            s.Barrier(s.d3d12Input.Get(), D3D12_RESOURCE_STATE_COMMON, D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE);
            s.bgraToRgba.Record(s.dev.Get(), s.list.Get(), s.d3d12Input.Get(), s.rgbaInput.Get(), 640, 360);
            s.Barrier(s.d3d12Input.Get(), D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE, D3D12_RESOURCE_STATE_COMMON);
            s.Barrier(s.rgbaInput.Get(), D3D12_RESOURCE_STATE_UNORDERED_ACCESS, D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE);

            if (s.adapterReady) {
                s.Barrier(s.adapter.proxy_color(), D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE, D3D12_RESOURCE_STATE_UNORDERED_ACCESS);
                s.Barrier(s.adapter.nr_motion(), D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE, D3D12_RESOURCE_STATE_UNORDERED_ACCESS);
                s.adapter.RecordPrepare(s.list.Get(),
                    D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE,
                    D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE,
                    D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE,
                    D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE);
            }
            bool compOk = s.adapterReady && s.adapter.RecordComposite(
                s.list.Get(), s.adapter.proxy_color(), D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE,
                opt.shadowHold, 1.2f, opt.style, opt.intensity, grade,
                opt.lookDarken, 0.0f, 0.0f, opt.sharpness,
                opt.fastPasses, opt.fastPassesFine, opt.fastPassesHaloLimit,
                true, opt.colourLimit, opt.hdrProtect, true, false,
                opt.skinDetail, opt.skinColour, opt.envDetail, opt.envColour, false, nullptr,
                opt.skinStructure, opt.skinLift,
                opt.figurineEnabled, opt.figurineAo, opt.figurineClarity,
                opt.figurineBloom, opt.figurineToneCurve, opt.figurineCurveStrength);
            if (!compOk) {
                allFramesOk = false;
                s.list->Close();
                break;
            }
            s.blit.RecordBlit(s.dev.Get(), s.list.Get(), s.nrOutDest.Get(), s.rgbaInput.Get(),
                fakeBlitTex.Get(), DXGI_FORMAT_R8G8B8A8_UNORM, 640, 360, false);
            s.Barrier(s.rgbaInput.Get(), D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE, D3D12_RESOURCE_STATE_UNORDERED_ACCESS);
            s.Barrier(fakeBlitTex.Get(), D3D12_RESOURCE_STATE_UNORDERED_ACCESS, D3D12_RESOURCE_STATE_COPY_SOURCE);
            s.Barrier(fakeBb.Get(), D3D12_RESOURCE_STATE_PRESENT, D3D12_RESOURCE_STATE_COPY_DEST);
            s.list->CopyResource(fakeBb.Get(), fakeBlitTex.Get());
            s.Barrier(fakeBb.Get(), D3D12_RESOURCE_STATE_COPY_DEST, D3D12_RESOURCE_STATE_PRESENT);
            s.Barrier(fakeBlitTex.Get(), D3D12_RESOURCE_STATE_COPY_SOURCE, D3D12_RESOURCE_STATE_UNORDERED_ACCESS);
            s.list->Close();
            ID3D12CommandList* lists[] = { s.list.Get() };
            s.queue->ExecuteCommandLists(1, lists);
            s.WaitGpu();
            if (FAILED(s.dev->GetDeviceRemovedReason())) allFramesOk = false;
        }
        if (allFramesOk) ++ok;
    }

    // 5. Verify presets + ShareCode parser
    Options ptest;
    ApplyPreset(ptest, "2d_anime");
    bool p2d = (ptest.figurineToneCurve == 2);
    ApplyPreset(ptest, "cinema");
    bool pcin = (ptest.figurineToneCurve == 1);
    std::string body = "st=0;in=1.00;tn=1;sk=-0.50;sl=0.40;fe=1;ftc=3";
    char crcBuf[8];
    std::snprintf(crcBuf, sizeof(crcBuf), "%04X", Crc16Ccitt(body));
    std::string sc = "A770NR1:" + body + "#" + crcBuf;
    if (p2d && pcin && ApplyShareCode(ptest, sc) && std::fabs(ptest.skinStructure + 0.50f) < 0.01f) ++ok;

    std::printf("CAPTURE_SELFTEST ok=%d/%d removed=%s\n", ok, total, HexHr(s.dev ? s.dev->GetDeviceRemovedReason() : E_FAIL).c_str());
    return (ok == total) ? 0 : 1;
}

// -----------------------------------------------------------------------------
// Global State & Window Proc
// -----------------------------------------------------------------------------
struct AppState {
    Options opt;
    NrSession session;
    HWND hwnd = nullptr;
    std::filesystem::path liveIniPath;
    std::filesystem::file_time_type lastIniMtime{};
    bool hasIniMtime = false;
    double fps = 0.0;
    bool borderless = false;
    WINDOWPLACEMENT savedPlacement{ sizeof(WINDOWPLACEMENT) };
};

void ToggleBorderlessFullscreen(AppState& app) {
    if (!app.hwnd) return;
    DWORD style = static_cast<DWORD>(GetWindowLongW(app.hwnd, GWL_STYLE));
    if (!app.borderless) {
        app.savedPlacement.length = sizeof(WINDOWPLACEMENT);
        GetWindowPlacement(app.hwnd, &app.savedPlacement);
        MONITORINFO mi{ sizeof(MONITORINFO) };
        if (GetMonitorInfoW(MonitorFromWindow(app.hwnd, MONITOR_DEFAULTTONEAREST), &mi)) {
            SetWindowLongW(app.hwnd, GWL_STYLE, style & ~WS_OVERLAPPEDWINDOW);
            SetWindowPos(app.hwnd, app.opt.overlay ? HWND_TOPMOST : HWND_TOP,
                mi.rcMonitor.left, mi.rcMonitor.top,
                mi.rcMonitor.right - mi.rcMonitor.left,
                mi.rcMonitor.bottom - mi.rcMonitor.top,
                SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
            app.borderless = true;
        }
    } else {
        SetWindowLongW(app.hwnd, GWL_STYLE, style | WS_OVERLAPPEDWINDOW);
        SetWindowPlacement(app.hwnd, &app.savedPlacement);
        SetWindowPos(app.hwnd, app.opt.overlay ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0,
            SWP_NOMOVE | SWP_NOSIZE | SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
        app.borderless = false;
    }
    LogMsg(std::string("F11 toggled borderless fullscreen -> ") + (app.borderless ? "ON" : "OFF"));
}

LRESULT CALLBACK WndProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    auto* app = reinterpret_cast<AppState*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
    switch (msg) {
    case WM_SIZE:
        if (app && wp != SIZE_MINIMIZED) {
            app->session.ResizeSwapChain(LOWORD(lp), HIWORD(lp));
        }
        return 0;
    case WM_SYSKEYDOWN:
        if (wp == VK_F10) return 0;
        break;
    case WM_SYSKEYUP:
        if (wp == VK_F10) return 0;
        break;
    case WM_SYSCOMMAND:
        if ((wp & 0xFFF0) == SC_KEYMENU) return 0;
        break;
    case WM_KEYDOWN:
        if (wp == VK_ESCAPE) {
            PostQuitMessage(0);
        }
        return 0;
    case WM_DESTROY:
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

void UpdateWindowTitle(AppState& app) {
    std::wstring aiTag = !app.opt.nrEnabled ? L"OFF"
        : (app.session.nrRuntime.Attached() ? (app.session.attachedModel == 0 ? L"AI:Small" : L"AI:Full") : L"Adapter");
    std::wstring title = L"OptiScaler-NR Capture | 预设: " + Utf8ToWide(app.opt.preset)
        + L" | NR: " + aiTag
        + L" | 对比: " + (app.opt.splitView ? L"分屏" : L"全屏")
        + L" | FPS: " + std::to_wstring(static_cast<int>(app.fps + 0.5))
        + L"  [F7预设 F8开关 F9分屏 F10置顶 F11全屏]";
    SetWindowTextW(app.hwnd, title.c_str());
}

} // namespace

int WINAPI wWinMain(HINSTANCE hInst, HINSTANCE, PWSTR, int nCmdShow) {
    int argc = 0;
    LPWSTR* argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    Options opt = ParseArgs(argc, argv);
    if (argv) LocalFree(argv);

    if (opt.selfTest) {
        return RunSelfTest();
    }

    winrt::init_apartment(winrt::apartment_type::multi_threaded);
    LogMsg("Starting OptiScaler-NR-Capture.exe preset=" + opt.preset);

    AppState app;
    app.opt = opt;
    app.liveIniPath = std::filesystem::path(GetExeDir()) / L"capture_live.ini";
    if (std::filesystem::exists(app.liveIniPath)) {
        std::error_code ec;
        app.lastIniMtime = std::filesystem::last_write_time(app.liveIniPath, ec);
        app.hasIniMtime = !ec;
        LoadLiveIni(app.opt, app.liveIniPath);
    }

    WNDCLASSEXW wc{ sizeof(WNDCLASSEXW) };
    wc.lpfnWndProc = WndProc;
    wc.hInstance = hInst;
    wc.hCursor = LoadCursorW(nullptr, MAKEINTRESOURCEW(32512));
    wc.hbrBackground = static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH));
    wc.lpszClassName = L"OptiScalerNRCaptureWnd";
    RegisterClassExW(&wc);

    app.hwnd = CreateWindowExW(0, wc.lpszClassName, L"OptiScaler-NR Capture",
        WS_OVERLAPPEDWINDOW, CW_USEDEFAULT, CW_USEDEFAULT, 1280, 720,
        nullptr, nullptr, hInst, nullptr);
    SetWindowLongPtrW(app.hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(&app));
    ShowWindow(app.hwnd, nCmdShow);

    if (!app.session.InitDevice(app.hwnd, 1280, 720)) {
        LogMsg("InitDevice failed!");
        MessageBoxW(app.hwnd, L"D3D12 / D3D11On12 初始化失败，请查看 logs\\capture.log", L"OptiScaler-NR Capture", MB_ICONERROR);
        return 1;
    }

    // Create WinRT Direct3DDevice from D3D11Device
    ComPtr<IDXGIDevice> dxgiDev;
    app.session.d3d11.As(&dxgiDev);
    winrt::com_ptr<::IInspectable> inspectable;
    CreateDirect3D11DeviceFromDXGIDevice(dxgiDev.Get(), inspectable.put());
    auto winrtDev = inspectable.as<winrt::Windows::Graphics::DirectX::Direct3D11::IDirect3DDevice>();

    // Create GraphicsCaptureItem
    winrt::Windows::Graphics::Capture::GraphicsCaptureItem item{ nullptr };
    auto interop = winrt::get_activation_factory<winrt::Windows::Graphics::Capture::GraphicsCaptureItem, IGraphicsCaptureItemInterop>();
    HRESULT hrItem = E_FAIL;
    if (!app.opt.monitorCapture && app.opt.targetHwnd && IsWindow(app.opt.targetHwnd)) {
        hrItem = interop->CreateForWindow(app.opt.targetHwnd, winrt::guid_of<winrt::Windows::Graphics::Capture::GraphicsCaptureItem>(), winrt::put_abi(item));
    } else {
        HMONITOR hmon = MonitorFromWindow(app.hwnd, MONITOR_DEFAULTTOPRIMARY);
        hrItem = interop->CreateForMonitor(hmon, winrt::guid_of<winrt::Windows::Graphics::Capture::GraphicsCaptureItem>(), winrt::put_abi(item));
    }
    if (FAILED(hrItem) || !item) {
        LogMsg("CreateGraphicsCaptureItem failed: " + HexHr(hrItem));
        MessageBoxW(app.hwnd, L"无法创建 WGC 捕获目标（窗口可能已关闭或受 DRM 保护）", L"OptiScaler-NR Capture", MB_ICONERROR);
        return 2;
    }

    auto size = item.Size();
    auto pool = winrt::Windows::Graphics::Capture::Direct3D11CaptureFramePool::CreateFreeThreaded(
        winrtDev, winrt::Windows::Graphics::DirectX::DirectXPixelFormat::B8G8R8A8UIntNormalized, 3, size);
    HANDLE frameEvent = CreateEventW(nullptr, FALSE, FALSE, nullptr);
    auto arrivedToken = pool.FrameArrived([frameEvent](auto const&, auto const&) {
        if (frameEvent) SetEvent(frameEvent);
    });
    auto captureSession = pool.CreateCaptureSession(item);
    captureSession.IsBorderRequired(false);
    captureSession.StartCapture();
    LogMsg("WGC Capture started: " + std::to_string(size.Width) + "x" + std::to_string(size.Height));

    auto startTime = std::chrono::steady_clock::now();
    auto lastIniCheck = startTime;
    auto lastFpsTime = startTime;
    int frames = 0;
    int totalFrames = 0;

    MSG msg{};
    bool running = true;
    bool prevHotkeyDown[5] = {};
    while (running) {
        while (PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) {
            if (msg.message == WM_QUIT) { running = false; break; }
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
        if (!running) break;

        // Global rising-edge hotkey polling (works even when video player/browser has focus)
        const int kHotkeys[5] = { VK_F7, VK_F8, VK_F9, VK_F10, VK_F11 };
        bool hotkeyChanged = false;
        for (int hk = 0; hk < 5; ++hk) {
            bool down = (GetAsyncKeyState(kHotkeys[hk]) & 0x8000) != 0;
            if (down && !prevHotkeyDown[hk]) {
                if (kHotkeys[hk] == VK_F7) {
                    static const char* kCycle[] = { "3d_anime", "2d_anime", "cinema", "game" };
                    int idx = 0;
                    for (int i = 0; i < 4; ++i) {
                        if (app.opt.preset == kCycle[i]) { idx = (i + 1) % 4; break; }
                    }
                    ApplyPreset(app.opt, kCycle[idx]);
                    LogMsg("Global F7 cycled preset -> " + app.opt.preset);
                    hotkeyChanged = true;
                } else if (kHotkeys[hk] == VK_F8) {
                    app.opt.nrEnabled = !app.opt.nrEnabled;
                    LogMsg(std::string("Global F8 toggled NR -> ") + (app.opt.nrEnabled ? "ON" : "OFF"));
                    hotkeyChanged = true;
                } else if (kHotkeys[hk] == VK_F9) {
                    app.opt.splitView = !app.opt.splitView;
                    LogMsg(std::string("Global F9 toggled splitView -> ") + (app.opt.splitView ? "ON" : "OFF"));
                    hotkeyChanged = true;
                } else if (kHotkeys[hk] == VK_F10) {
                    app.opt.overlay = !app.opt.overlay;
                    SetWindowPos(app.hwnd, app.opt.overlay ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0,
                        SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
                    LogMsg(std::string("Global F10 toggled overlay/topmost -> ") + (app.opt.overlay ? "ON" : "OFF"));
                    hotkeyChanged = true;
                } else if (kHotkeys[hk] == VK_F11) {
                    ToggleBorderlessFullscreen(app);
                    hotkeyChanged = true;
                }
            }
            prevHotkeyDown[hk] = down;
        }
        if (hotkeyChanged) {
            UpdateWindowTitle(app);
        }

        auto now = std::chrono::steady_clock::now();
        if (std::chrono::duration_cast<std::chrono::milliseconds>(now - lastIniCheck).count() >= 250) {
            lastIniCheck = now;
            std::error_code ec;
            if (std::filesystem::exists(app.liveIniPath, ec)) {
                auto mt = std::filesystem::last_write_time(app.liveIniPath, ec);
                if (!ec && (!app.hasIniMtime || mt != app.lastIniMtime)) {
                    app.lastIniMtime = mt;
                    app.hasIniMtime = true;
                    LoadLiveIni(app.opt, app.liveIniPath);
                    UpdateWindowTitle(app);
                }
            }
        }

        // Drain to latest frame; explicitly Close() skipped frames so WGC pool never stalls
        winrt::Windows::Graphics::Capture::Direct3D11CaptureFrame frame{ nullptr };
        while (auto next = pool.TryGetNextFrame()) {
            if (frame) frame.Close();
            frame = std::move(next);
        }

        if (frame) {
            auto fSize = frame.ContentSize();
            if (fSize.Width > 0 && fSize.Height > 0) {
                {
                    auto surf = frame.Surface();
                    auto access = surf.as<Windows::Graphics::DirectX::Direct3D11::IDirect3DDxgiInterfaceAccess>();
                    ComPtr<ID3D11Texture2D> tex11;
                    if (SUCCEEDED(access->GetInterface(IID_PPV_ARGS(&tex11)))) {
                        app.session.ProcessAndPresent(tex11.Get(),
                            static_cast<uint32_t>(fSize.Width),
                            static_cast<uint32_t>(fSize.Height),
                            app.opt);
                        ++frames;
                        ++totalFrames;
                    }
                    tex11.Reset();
                    access = nullptr;
                    surf = nullptr;
                }
                frame.Close();
                if (fSize.Width != size.Width || fSize.Height != size.Height) {
                    size = fSize;
                    pool.Recreate(winrtDev, winrt::Windows::Graphics::DirectX::DirectXPixelFormat::B8G8R8A8UIntNormalized, 3, size);
                }
            } else {
                frame.Close();
            }
        } else {
            MsgWaitForMultipleObjects(1, &frameEvent, FALSE, 16, QS_ALLINPUT);
        }

        auto dtMs = std::chrono::duration_cast<std::chrono::milliseconds>(now - lastFpsTime).count();
        if (dtMs >= 500) {
            app.fps = frames * 1000.0 / static_cast<double>(dtMs);
            frames = 0;
            lastFpsTime = now;
            UpdateWindowTitle(app);
        }
        if (app.opt.selfTestWgc &&
            std::chrono::duration_cast<std::chrono::milliseconds>(now - startTime).count() >= 1500) {
            running = false;
        }
    }

    pool.FrameArrived(arrivedToken);
    captureSession.Close();
    pool.Close();
    if (frameEvent) CloseHandle(frameEvent);
    app.session.Shutdown();
    if (app.opt.selfTestWgc) {
        std::printf("WGC_LIVE_TEST frames=%d\n", totalFrames);
        LogMsg("WGC_LIVE_TEST frames=" + std::to_string(totalFrames));
        return (totalFrames >= 2) ? 0 : 1;
    }
    return 0;
}
