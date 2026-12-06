#include "../src/native_fonts.hpp"
#include "../third_party/minhook/MinHook.h"
#include <objidl.h>
#include <gdiplus.h>
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cwchar>
#include <limits>
#include <string>

using namespace Gdiplus;
using namespace Gdiplus::DllExports;
namespace {
int pane_resizes = 0;
LRESULT CALLBACK layout_fixture_proc(HWND window, UINT message, WPARAM wparam, LPARAM lparam) {
    if (message == WM_SIZE) ++pane_resizes;
    return DefWindowProcW(window, message, wparam, lparam);
}
void require(bool value, const char* message) { if (!value) { std::fprintf(stderr, "FAIL [native] %s\n", message); std::exit(1); } }
void pass(const char* message) { std::printf("PASS [native] %s\n", message); }
unsigned dpi() { HDC dc = GetDC(nullptr); const int value = GetDeviceCaps(dc, LOGPIXELSY); ReleaseDC(nullptr, dc); return value; }
LOGFONTW source_font(int points = 10, bool bold = false) {
    LOGFONTW lf{}; lf.lfHeight = -MulDiv(points, dpi(), 72); lf.lfWeight = bold ? FW_BOLD : FW_NORMAL;
    lf.lfCharSet = DEFAULT_CHARSET; lf.lfQuality = CLEARTYPE_QUALITY;
    wcscpy_s(lf.lfFaceName, L"HarmonyOS Sans SC"); return lf;
}
LOGFONTW actual_font(const LOGFONTW& source) {
    HFONT font = CreateFontIndirectW(&source); require(font != nullptr, "CreateFontIndirectW failed");
    LOGFONTW actual{}; require(GetObjectW(font, sizeof(actual), &actual) == sizeof(actual), "Cannot read font");
    DeleteObject(font); return actual;
}
void policy_tests() {
    using namespace bambu_ar;
    require(is_native_ui_family(L"HarmonyOS Sans SC") && is_native_ui_family(L"harmonyos sans sc"), "Host font family not recognized");
    for (const auto* name : {L"Consolas", L"Segoe MDL2 Assets", L"Segoe UI", L"Symbol", L"@HarmonyOS Sans SC", L"HarmonyOS Sans SC icons"}) require(!is_native_ui_family(name), "Unrelated/vertical/icon font selected");
    for (unsigned value : {96u, 120u, 144u, 192u, 288u}) {
        float previous = 0;
        for (float scale : {.75f, .90f, 1.00f, 1.10f, 1.25f, 1.40f, 1.60f}) {
            const float result = native_font_size(10.0f * value / 72, scale, 12, value, true);
            require(result >= 12.0f * value / 72 && result >= previous, "Floor/scale is not DPI-aware and monotonic"); previous = result;
        }
    }
    require(native_font_size(18, 1.6f, 12, 96, false) > 28, "Large headings were shrunk");
    require(native_font_size(10, 1.1f, 12, 192, false) == 12, "GDI+ point units scaled twice for DPI");
    for (float bad : {0.f, -1.f, std::numeric_limits<float>::infinity(), std::numeric_limits<float>::quiet_NaN()}) require(native_font_size(bad, 1.1f, 12, 96, true) == 0, "Invalid size accepted");
    require(!native_font_size(12, .5f, 12, 96, true) && !native_font_size(12, 1.1f, 30, 96, true), "Invalid font configuration accepted");
    require(native_arabic_startup_config("{\"language\" : \"ar\"}"), "Arabic startup language missed");
    require(native_arabic_startup_config("{\"language\":\"ar_SA\"}"), "Arabic locale missed");
    for (const auto& text : {"{}", "{\"language\":\"tr_TR\"}", "{\"language\":\"en_GB\"}", "{\"note\":\"language ar\"}", "{\"note\":\"\\\"language\\\":\\\"ar\\\"\"}", "{\"language\":\"arbitrary\"}"}) require(!native_arabic_startup_config(text), "Non-Arabic startup language enabled font replacement");
    pass("font scope, 75-160% scale, 96-288 DPI, minimum size, validation, language opt-in");
}

void render_sample(const std::wstring& output) {
    const int width = 1100, height = 510;
    HDC dc = CreateCompatibleDC(nullptr);
    BITMAPINFO info{}; info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER); info.bmiHeader.biWidth = width;
    info.bmiHeader.biHeight = -height; info.bmiHeader.biPlanes = 1; info.bmiHeader.biBitCount = 32; info.bmiHeader.biCompression = BI_RGB;
    void* pixels = nullptr; HBITMAP bitmap = CreateDIBSection(dc, &info, DIB_RGB_COLORS, &pixels, nullptr, 0);
    const auto old_bitmap = SelectObject(dc, bitmap);
    RECT whole{0,0,width,height}; HBRUSH background = CreateSolidBrush(RGB(40,42,46)); FillRect(dc, &whole, background); DeleteObject(background);
    SetBkMode(dc, TRANSPARENT); SetTextColor(dc, RGB(240,240,240));
    const wchar_t* samples[] = {
        L"\x0625\x0639\x062f\x0627\x062f\x0627\x062a AMS",
        L"\x0642\x0631\x0627\x0621\x0629 \x062e\x064a\x0637 \x0627\x0644\x0637\x0628\x0627\x0639\x0629 \x0639\x0646\x062f \x0627\x0644\x0625\x062f\x062e\x0627\x0644",
        L"\x0633\x064a\x0642\x0631\x0623 AMS \x0645\x0639\x0644\x0648\x0645\x0627\x062a \x062e\x064a\x0637 \x0627\x0644\x0637\x0628\x0627\x0639\x0629 \x062a\x0644\x0642\x0627\x0626\x064a\x0627\x064b \x0639\x0646\x062f \x0625\x062f\x062e\x0627\x0644 \x062e\x064a\x0637 Bambu Lab \x062c\x062f\x064a\x062f. \x064a\x0633\x062a\x063a\x0631\x0642 \x0630\x0644\x0643 \x062d\x0648\x0627\x0644\x064a 20 \x062b\x0627\x0646\x064a\x0629.",
        L"\x0645\x0639\x0627\x064a\x0631\x0629 \x062f\x064a\x0646\x0627\x0645\x064a\x0643\x064a\x0629 \x0627\x0644\x062a\x062f\x0641\x0642",
        L"\x0627\x0644\x0637\x0627\x0628\x0639\x0629 \x0627\x0644\x0645\x062d\x062f\x062f\x0629 (A1) \x0644\x0627 \x062a\x0637\x0627\x0628\x0642 \x0625\x0639\x062f\x0627\x062f\x0627\x062a \x0645\x0644\x0641 \x0627\x0644\x0637\x0628\x0627\x0639\x0629."
    };
    for (int column=0; column<2; ++column) {
        bambu_ar::set_native_arabic_language(column == 1);
        int y = 22;
        LOGFONTW header{}; header.lfHeight = -20; wcscpy_s(header.lfFaceName, L"Segoe UI");
        HFONT font = CreateFontIndirectW(&header); const auto old_font = SelectObject(dc,font);
        RECT title{column*550+20,y,column*550+530,y+32}; DrawTextW(dc,column ? L"Full Mode native font fix" : L"Original native font path",-1,&title,DT_LEFT|DT_SINGLELINE); SelectObject(dc,old_font); DeleteObject(font); y += 55;
        for (int row=0; row<5; ++row) {
            auto request = source_font(row == 0 ? 11 : row == 4 ? 8 : 10, row <= 1);
            font = CreateFontIndirectW(&request); SelectObject(dc,font);
            RECT area{column*550+24,y,column*550+526,height-14}; RECT measured=area;
            DrawTextW(dc,samples[row],-1,&measured,DT_CALCRECT|DT_WORDBREAK|DT_RTLREADING|DT_RIGHT);
            area.bottom=measured.bottom; DrawTextW(dc,samples[row],-1,&area,DT_WORDBREAK|DT_RTLREADING|DT_RIGHT);
            y=measured.bottom+24; SelectObject(dc,old_font); DeleteObject(font);
        }
        require(y < height, "Sample text clipped vertically");
    }
    SelectObject(dc,old_bitmap); DeleteDC(dc);
    Bitmap image(bitmap,nullptr);
    const CLSID png{0x557cf406,0x1a04,0x11d3,{0x9a,0x73,0x00,0x00,0xf8,0x1e,0xf3,0x2e}};
    require(image.Save(output.c_str(),&png,nullptr) == Ok, "Cannot save native rendering evidence");
    DeleteObject(bitmap);
    pass("rendered Arabic headings, wrapped AMS explanation, mixed Latin, send options and small warning");
}
}

int wmain(int argc, wchar_t** argv) {
    require(argc >= 6, "Usage: test_native_fonts regular.ttf bold.ttf original.ttf outside.dll output.png");
    std::setvbuf(stdout, nullptr, _IONBF, 0); std::setvbuf(stderr, nullptr, _IONBF, 0);
    SetProcessDPIAware(); policy_tests();
    bambu_ar::NativeFontOptions options; options.regular_file=argv[1]; options.bold_file=argv[2];
    if (argc > 6) options.scale = std::wcstof(argv[6],nullptr);
    bambu_ar::HookRequest hooks[3]{};
    require(bambu_ar::prepare_native_font_hooks(GetModuleHandleW(nullptr),options,hooks), "Cannot prepare native font hooks");
    require(MH_Initialize() == MH_OK, "MinHook init failed");
    size_t calls = 0;
    const auto rolled_back=bambu_ar::create_hook_group(hooks,std::size(hooks),[&](const auto& hook) { return ++calls != std::size(hooks) && MH_CreateHook(hook.target,hook.detour,hook.original)==MH_OK; },[](void* target) { return MH_RemoveHook(target)==MH_OK; });
    require(rolled_back == bambu_ar::HookGroupResult::declined && *hooks[0].original == nullptr, "Partial native hook group was not rolled back");
    const auto group=bambu_ar::create_hook_group(hooks,std::size(hooks),[](const auto& hook) { return MH_CreateHook(hook.target,hook.detour,hook.original)==MH_OK; },[](void* target) { return MH_RemoveHook(target)==MH_OK; });
    require(group==bambu_ar::HookGroupResult::installed, "Native hook group creation failed");
    bambu_ar::set_native_arabic_language(true);
    const auto source=source_font();
    require(actual_font(source).lfHeight==source.lfHeight, "Disabled hooks changed a font");
    require(MH_EnableHook(MH_ALL_HOOKS)==MH_OK, "Native hook activation failed");
    bambu_ar::set_native_arabic_language(false);
    require(actual_font(source).lfHeight==source.lfHeight, "English/Turkish UI was changed");
    bambu_ar::set_native_arabic_language(true);
    const auto actual=actual_font(source);
    const auto expected=-static_cast<LONG>(std::lround(bambu_ar::native_font_size(-static_cast<float>(source.lfHeight),options.scale,12,dpi(),true)));
    require(actual.lfHeight==expected && std::wstring(actual.lfFaceName)==bambu_ar::native_regular_family(), "Native GDI size/family did not change");
    HFONT row_font=CreateFontIndirectW(&source); HDC row_dc=CreateCompatibleDC(nullptr);
    auto row_previous=SelectObject(row_dc,row_font); TEXTMETRICW row_metrics{};
    require(GetTextMetricsW(row_dc,&row_metrics) && row_metrics.tmHeight<=MulDiv(28,dpi(),96),"Native font overflows Bambu's fixed 28-DIP option row");
    SelectObject(row_dc,row_previous); DeleteDC(row_dc); DeleteObject(row_font);
    // These captions share constrained single-line rows with option buttons.
    HFONT caption_font=CreateFontIndirectW(&source); HDC caption_dc=CreateCompatibleDC(nullptr);
    auto caption_previous=SelectObject(caption_dc,caption_font);
    const wchar_t* compact_captions[]={L"تسوية السطح",L"ألوان خارجية"};
    const int budgets[]={150,110};
    for(int i=0;i<2;++i) { SIZE extent{}; require(GetTextExtentPoint32W(caption_dc,compact_captions[i],static_cast<int>(wcslen(compact_captions[i])),&extent)!=0,"Cannot measure compact caption"); require(extent.cx<=MulDiv(budgets[i],dpi(),96),"Compact caption exceeds its fixed-row budget"); }
    SelectObject(caption_dc,caption_previous); DeleteDC(caption_dc); DeleteObject(caption_font);
    pass("compact bed-leveling and external-spool captions fit fixed-row width budgets");
    auto bold=source_font(10,true); bold.lfItalic=1; bold.lfUnderline=1; bold.lfStrikeOut=1;
    const auto styled=actual_font(bold);
    require(styled.lfWeight==FW_BOLD && styled.lfItalic && styled.lfUnderline && styled.lfStrikeOut, "Native font styles were lost");
    LOGFONTW adjusted=actual; require(actual_font(adjusted).lfHeight==actual.lfHeight, "Adjusted font was scaled twice");
    for (const auto* name : {L"Consolas", L"Segoe MDL2 Assets", L"Segoe UI"}) { auto other=source; wcscpy_s(other.lfFaceName,name); require(actual_font(other).lfHeight==other.lfHeight,"Unrelated font changed"); }
    auto symbol=source; symbol.lfCharSet=SYMBOL_CHARSET; require(actual_font(symbol).lfHeight==symbol.lfHeight,"Symbol font changed");
    HMODULE outside=LoadLibraryW(argv[4]); require(outside!=nullptr,"Cannot load caller-isolation fixture");
    auto external=reinterpret_cast<HFONT (*)(const LOGFONTW*)>(GetProcAddress(outside,"native_font_outside_call")); require(external!=nullptr,"Caller fixture export missing");
    HFONT outside_font=external(&source); LOGFONTW outside_info{}; GetObjectW(outside_font,sizeof(outside_info),&outside_info); DeleteObject(outside_font); FreeLibrary(outside);
    require(outside_info.lfHeight==source.lfHeight,"Font call from another module was changed");
    pass("atomic hook rollback/activation, native GDI font/style, idempotence, language and module isolation");

    // GDI+ receives the original wxFont metadata, not the already-adjusted HFONT.
    GpFontCollection* original_collection=nullptr; require(GdipNewPrivateFontCollection(&original_collection)==Ok,"Cannot create original font collection");
    require(GdipPrivateAddFontFile(original_collection,argv[3])==Ok,"Cannot load Bambu UI font for GDI+ test");
    AddFontResourceExW(argv[3],FR_PRIVATE,nullptr);
    GpFontFamily* borrowed_family=nullptr; int found=0; require(GdipGetFontCollectionFamilyList(original_collection,1,&borrowed_family,&found)==Ok && found==1,"Cannot get original family");
    GpFontFamily* original_family=nullptr; require(GdipCloneFontFamily(borrowed_family,&original_family)==Ok,"Cannot clone original family");
    wchar_t original_name[LF_FACESIZE]{}; GdipGetFamilyName(original_family,original_name,0x409);
    require(bambu_ar::is_native_ui_family(original_name),"Fixture is not the Bambu Label font");
    for (auto unit : {UnitPixel,UnitPoint}) {
        GpFont* font=nullptr; require(GdipCreateFont(original_family,10,FontStyleRegular,unit,&font)==Ok,"GDI+ font creation failed");
        REAL size=0; GdipGetFontSize(font,&size);
        const auto desired=bambu_ar::native_font_size(10,options.scale,12,dpi(),unit==UnitPixel);
        require(std::abs(size-desired)<.01f,"GDI+ size differs from measurement policy");
        GpFontFamily* measured_family=nullptr;
        require(GdipGetFamily(font,&measured_family)==Ok && measured_family,"Cannot obtain created font family for wx metrics");
        UINT16 em_height=0;
        require(GdipGetEmHeight(measured_family,FontStyleRegular,&em_height)==Ok && em_height>0,"Cannot measure created font family");
        require(GdipDeleteFontFamily(measured_family)==Ok,"Cannot release created font family after measurement");
        GdipDeleteFont(font);
    }
    bambu_ar::set_native_arabic_language(false);
    GpFont* untouched=nullptr; require(GdipCreateFont(original_family,10,FontStyleRegular,UnitPoint,&untouched)==Ok,"Original GDI+ font failed");
    REAL unscaled=0; GdipGetFontSize(untouched,&unscaled); GdipDeleteFont(untouched); require(unscaled==10,"Non-Arabic GDI+ font changed");
    bambu_ar::set_native_arabic_language(true);
    pass("GDI+ pixel/point units and language isolation use the same font policy");
    const auto resources=GetGuiResources(GetCurrentProcess(),GR_GDIOBJECTS);
    for (int i=0;i<1000;++i) { auto font=CreateFontIndirectW(&source); require(font!=nullptr,"Repeated font creation failed"); DeleteObject(font); }
    require(GetGuiResources(GetCurrentProcess(),GR_GDIOBJECTS)<=resources+1,"GDI objects leaked across repeated font requests");
    require(bambu_ar::native_font_replacements()>=1000,"No replacement requests observed");
    // A first-show layout event is scoped to the Send dialog and Arabic mode.
    HWND dialog=CreateWindowExW(0,L"STATIC",L"Send print job",WS_POPUP,-32000,-32000,700,680,nullptr,nullptr,GetModuleHandleW(nullptr),nullptr);
    require(dialog!=nullptr,"Cannot create layout fixture window");
    WNDCLASSW pane_class{}; pane_class.lpfnWndProc=layout_fixture_proc; pane_class.hInstance=GetModuleHandleW(nullptr); pane_class.lpszClassName=L"wxWindowNR";
    RegisterClassW(&pane_class);
    HWND pane=CreateWindowExW(0,L"wxWindowNR",L"",WS_CHILD|WS_VISIBLE,0,0,700,600,dialog,nullptr,GetModuleHandleW(nullptr),nullptr);
    require(pane!=nullptr,"Cannot create scrolled-pane layout fixture");
    pane_resizes=0;
    auto reflows=bambu_ar::native_dialog_reflows();
    ShowWindow(dialog,SW_SHOWNOACTIVATE);
    require(bambu_ar::native_dialog_reflows()==reflows+1,"First-show Send dialog layout was not queued");
    MSG layout_message{};
    require(PeekMessageW(&layout_message,dialog,WM_SIZE,WM_SIZE,PM_REMOVE)!=0,"Layout message missing");
    require(LOWORD(layout_message.lParam)==700 && HIWORD(layout_message.lParam)==680,"Layout message changed client dimensions");
    RECT restored_pane{}; GetClientRect(pane,&restored_pane);
    require(pane_resizes==2 && restored_pane.right==700 && restored_pane.bottom==600,"Pane did not receive real size events with its original geometry restored");
    const auto deadline=GetTickCount64()+1500;
    while(bambu_ar::native_dialog_reflows()==reflows+1 && GetTickCount64()<deadline) {
        MSG message{}; while(PeekMessageW(&message,nullptr,0,0,PM_REMOVE)) { TranslateMessage(&message); DispatchMessageW(&message); }
        Sleep(1);
    }
    require(bambu_ar::native_dialog_reflows()==reflows+2,"Bounded deferred layout pass did not execute");
    require(pane_resizes==4,"Deferred pass did not refresh the pane");
    HWND external_label=CreateWindowExW(0,L"STATIC",L"\u0623\u0644\u0648\u0627\u0646 \u062e\u0627\u0631\u062c\u064a\u0629",WS_CHILD,0,0,100,20,pane,nullptr,GetModuleHandleW(nullptr),nullptr);
    require(external_label!=nullptr,"Cannot create asynchronous external-spool label");
    ShowWindow(external_label,SW_SHOWNOACTIVATE);
    const auto row_deadline=GetTickCount64()+1500;
    while(bambu_ar::native_dialog_reflows()==reflows+2 && GetTickCount64()<row_deadline) {
        MSG message{}; while(PeekMessageW(&message,nullptr,0,0,PM_REMOVE)) { TranslateMessage(&message); DispatchMessageW(&message); }
        Sleep(1);
    }
    require(bambu_ar::native_dialog_reflows()==reflows+3 && pane_resizes==6,"Late external-spool row did not trigger one layout refresh");
    reflows++;
    reflows++;
    ShowWindow(dialog,SW_SHOWNA);
    require(bambu_ar::native_dialog_reflows()==reflows+1,"Visible dialog queued repeated layouts");
    ShowWindow(dialog,SW_HIDE); bambu_ar::set_native_arabic_language(false);
    ShowWindow(dialog,SW_SHOWNOACTIVATE);
    require(bambu_ar::native_dialog_reflows()==reflows+1,"English session queued an Arabic layout override");
    ShowWindow(dialog,SW_HIDE); bambu_ar::set_native_arabic_language(true);
    SetWindowTextW(dialog,L"Unrelated dialog"); ShowWindow(dialog,SW_SHOWNOACTIVATE);
    require(bambu_ar::native_dialog_reflows()==reflows+1,"Unrelated dialog layout changed");
    DestroyWindow(dialog);
    pass("first-show Send layout refresh is bounded and excludes other dialogs/languages");
    render_sample(argv[5]);
    std::wprintf(L"Native regular=%ls bold=%ls scale=%.2f\n",bambu_ar::native_regular_family().c_str(),bambu_ar::native_bold_family().c_str(),options.scale);
    GdipDeleteFontFamily(original_family); GdipDeletePrivateFontCollection(&original_collection);
    require(MH_DisableHook(MH_ALL_HOOKS)==MH_OK && MH_Uninitialize()==MH_OK,"Hook teardown failed");
    pass("1000 native font requests without GDI handle leaks");
    return 0;
}
