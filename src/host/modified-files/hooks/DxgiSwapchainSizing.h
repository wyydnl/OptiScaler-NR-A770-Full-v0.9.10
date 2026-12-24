#pragma once

#include <windows.h>
#include <dxgi.h>
#include <dxgi1_2.h>
#include <cwchar>
#include <cwctype>

// DXGI accepts zero dimensions for HWND chains; zero is not an overlay size.
// Do not apply this rule to CoreWindow or DirectComposition descriptors.
inline bool IsSmallHwndSwapchain(UINT width, UINT height)
{
    return (width != 0 && width < 100) || (height != 0 && height < 100);
}

// Third-party injected overlays (e.g. Cabbird mod manager) create their own swapchains for
// hooking/drawing. Wrapping those in FG breaks both the overlay and the game's FG swapchain.
inline bool IsForeignOverlayCaller()
{
    static const wchar_t* kModules[] = { L"Cabbird.Core.dll", L"Cabbird.dll" };
    HMODULE targets[2] {};
    bool any = false;
    for (int i = 0; i < 2; ++i) { targets[i] = GetModuleHandleW(kModules[i]); any |= targets[i] != nullptr; }
    if (!any) return false;
    void* frames[62] {};
    const USHORT n = RtlCaptureStackBackTrace(0, 62, frames, nullptr);
    for (USHORT f = 0; f < n; ++f)
    {
        HMODULE mod = nullptr;
        if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                                static_cast<LPCWSTR>(frames[f]), &mod))
            continue;
        for (HMODULE t : targets)
            if (t && mod == t) return true;
    }
    return false;
}

// Window-based detection of injected overlay windows (Cabbird standalone overlay etc.).
// Works even when the overlay creates its swapchain before the game does.
inline bool IsForeignOverlayWindow(HWND window)
{
    if (!window || !IsWindow(window)) return false;
    const LONG_PTR exStyle = GetWindowLongPtrW(window, GWL_EXSTYLE);
    if (exStyle & (WS_EX_TRANSPARENT | WS_EX_NOREDIRECTIONBITMAP)) return true;
    if ((exStyle & WS_EX_LAYERED) && GetWindow(window, GW_OWNER) != nullptr) return true;
    wchar_t path[MAX_PATH] {};
    auto inst = reinterpret_cast<HMODULE>(GetWindowLongPtrW(window, GWLP_HINSTANCE));
    if (inst && GetModuleFileNameW(inst, path, MAX_PATH))
    {
        for (wchar_t* p = path; *p; ++p) *p = towlower(*p);
        if (wcsstr(path, L"cabbird")) return true;
    }
    wchar_t cls[128] {};
    if (GetClassNameW(window, cls, 128))
    {
        for (wchar_t* p = cls; *p; ++p) *p = towlower(*p);
        if (wcsstr(cls, L"cabbird")) return true;
    }
    return false;
}

inline bool IsSecondaryOverlayWindow(HWND window, HWND activeMainWindow, bool hasActiveSwapchain)
{
    if (IsForeignOverlayWindow(window) || IsForeignOverlayCaller())
        return true;
    if (!window || !hasActiveSwapchain || !activeMainWindow || window == activeMainWindow)
        return false;
    if (!IsWindow(activeMainWindow))
        return false;
    const LONG_PTR exStyle = GetWindowLongPtrW(window, GWL_EXSTYLE);
    const bool overlayStyle =
        (exStyle & (WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE)) != 0;
    const bool owned = GetWindow(window, GW_OWNER) != nullptr;
    return overlayStyle || owned;
}

inline bool ResolveWindowSizedSwapchain(DXGI_SWAP_CHAIN_DESC1& desc, HWND window)
{
    if ((desc.Width != 0 && desc.Height != 0) || !window) return false;
    RECT rect {};
    if (!GetClientRect(window, &rect) || rect.right <= rect.left || rect.bottom <= rect.top) return false;
    if (desc.Width == 0) desc.Width = UINT(rect.right - rect.left);
    if (desc.Height == 0) desc.Height = UINT(rect.bottom - rect.top);
    return true;
}

// Resolve DXGI's 0x0 "use the window's client size" descriptor before the small-swapchain
// heuristic and before FG/interop can substitute a different HWND. Only modify our local copy.
// Window visibility is not a size test: games often create the swapchain before showing the window.
inline bool ResolveWindowSizedSwapchain(DXGI_SWAP_CHAIN_DESC& desc)
{
    DXGI_SWAP_CHAIN_DESC1 size {};
    size.Width = desc.BufferDesc.Width;
    size.Height = desc.BufferDesc.Height;
    if (!ResolveWindowSizedSwapchain(size, desc.OutputWindow)) return false;
    desc.BufferDesc.Width = size.Width;
    desc.BufferDesc.Height = size.Height;
    return true;
}

inline bool IsCompositionWindow(HWND window)
{
    DWORD pid = 0;
    RECT rect {};
    return window != nullptr && window != GetConsoleWindow() && GetWindow(window, GW_OWNER) == nullptr &&
           GetWindowThreadProcessId(window, &pid) != 0 && pid == GetCurrentProcessId() &&
           GetClientRect(window, &rect) && rect.right - rect.left >= 100 && rect.bottom - rect.top >= 100;
}

inline HWND FindCompositionWindow()
{
    const HWND foreground = GetForegroundWindow();
    if (IsCompositionWindow(foreground))
        return foreground;
    struct Search { HWND window = nullptr; unsigned int count = 0; } search;
    EnumWindows([](HWND window, LPARAM context) -> BOOL {
        auto& found = *reinterpret_cast<Search*>(context);
        if (IsCompositionWindow(window)) { found.window = window; ++found.count; }
        return TRUE;
    }, reinterpret_cast<LPARAM>(&search));
    return search.count == 1 ? search.window : nullptr;
}
