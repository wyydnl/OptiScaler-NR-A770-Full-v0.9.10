#pragma once
#include <imgui/imgui.h>
#include <Windows.h>
#include <string>

namespace MenuFont
{
// Default UI uses one family for Latin, digits and Chinese. The DLL owns the
// resource bytes, so the atlas must not free them on context teardown.
inline ImFont* AddUnified(ImFontAtlas* atlas, void* data, int bytes, float size)
{
    ImFontConfig config;
    config.FontDataOwnedByAtlas = false;
    static const ImWchar ranges[] = {0x20, 0xFF, 0x2000, 0x2FFF, 0x3000, 0x9FFF, 0xFF00, 0xFFEF, 0};
    return atlas->AddFontFromMemoryTTF(data, bytes, size, &config, ranges);
}

// Fallback for an explicitly selected custom font or the legacy non-HQ font.
// Noto's large ascender/descender box makes its regular CJK strokes look smaller
// next to Hack/Proggy at the same nominal size. Compensate the glyph face, not
// the UI scale, and share the base font's offset for mixed labels such as "NR 模型".
inline ImFont* MergeChinese(ImFontAtlas* atlas, void* data, int bytes)
{
    ImFont* base = atlas->Fonts.back();
    const float baseSize = base->Sources[0]->SizePixels;
    ImFontConfig config;
    config.MergeMode = true;
    config.FontDataOwnedByAtlas = false;
    config.GlyphOffset.y = base->Sources[0]->GlyphOffset.y;
    static const ImWchar ranges[] = {0x2000, 0x206F, 0x3000, 0x9FFF, 0xFF00, 0xFFEF, 0};
    return atlas->AddFontFromMemoryTTF(data, bytes, baseSize * 1.08f, &config, ranges);
}

// Lazy on-demand fallback using Windows system CJK fonts so characters outside
// the compact embedded NotoSansSC-Menu subset never render as '?'.
inline ImFont* MergeSystemChineseFallback(ImFontAtlas* atlas, bool unifiedBase)
{
    if (!atlas || atlas->Fonts.empty())
        return nullptr;

    ImFont* base = atlas->Fonts.back();
    if (!base || base->Sources.empty())
        return nullptr;

    const float baseSize = base->Sources[0]->SizePixels;
    char winDir[MAX_PATH]{};
    const UINT len = GetWindowsDirectoryA(winDir, MAX_PATH);
    const std::string fontsDir =
        (len > 0 && len < MAX_PATH) ? (std::string(winDir) + "\\Fonts\\") : std::string("C:\\Windows\\Fonts\\");

    struct Candidate
    {
        const char* file;
        float scaleUnified;
        float scaleMerged;
    };
    static constexpr Candidate kCandidates[] = {
        {"msyh.ttc", 0.92f, 1.00f},
        {"msyh.ttf", 0.92f, 1.00f},
        {"simhei.ttf", 0.72f, 0.78f},
        {"simsun.ttc", 0.92f, 1.00f},
    };

    static const ImWchar ranges[] = {0x2000, 0x2FFF, 0x3000, 0x9FFF, 0xFF00, 0xFFEF, 0};
    for (const auto& c : kCandidates)
    {
        const std::string path = fontsDir + c.file;
        if (GetFileAttributesA(path.c_str()) == INVALID_FILE_ATTRIBUTES)
            continue;

        ImFontConfig config;
        config.MergeMode = true;
        config.FontNo = 0;
        config.Flags |= ImFontFlags_NoLoadError;
        config.GlyphOffset.y = base->Sources[0]->GlyphOffset.y;
        const float sz = baseSize * (unifiedBase ? c.scaleUnified : c.scaleMerged);
        if (ImFont* merged = atlas->AddFontFromFileTTF(path.c_str(), sz, &config, ranges))
            return merged;
    }
    return nullptr;
}
}
