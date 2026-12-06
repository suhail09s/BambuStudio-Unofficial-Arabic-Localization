#include "hook_discovery.hpp"

#include <algorithm>
#include <climits>
#include <cstring>

namespace bambu_ar {

bool is_rva_range_valid(const ModuleLayout& m, uint32_t rva, size_t len) {
    if (!m.base || len > m.image_size) return false;
    return rva <= m.image_size - static_cast<uint32_t>(len);
}

bool is_text_rva_valid(const ModuleLayout& m, uint32_t rva, size_t len) {
    if (!m.base || !m.text.va || m.text.vsize < len) return false;
    uint32_t text_end = m.text.va + m.text.vsize;
    if (text_end < m.text.va || text_end > m.image_size) return false;
    return rva >= m.text.va && rva <= text_end - static_cast<uint32_t>(len);
}

bool is_data_rva_valid(const ModuleLayout& m, uint32_t rva, size_t len) {
    if (!m.base || !m.data.va || m.data.vsize < len) return false;
    uint32_t data_end = m.data.va + m.data.vsize;
    if (data_end < m.data.va || data_end > m.image_size) return false;
    return rva >= m.data.va && rva <= data_end - static_cast<uint32_t>(len);
}

namespace {

bool is_valid_fn_entry(const ModuleLayout& m, const IMAGE_RUNTIME_FUNCTION_ENTRY* fn) {
    if (!fn) return false;
    if (fn->BeginAddress == 0 || fn->EndAddress <= fn->BeginAddress) return false;
    return is_text_rva_valid(m, fn->BeginAddress) && fn->EndAddress <= m.text.va + m.text.vsize;
}

uint32_t find_add_font_rva(const ModuleLayout& m, uint32_t hint_near_rva) {
    if (!is_rva_range_valid(m, m.text.va, m.text.vsize)) return 0;

    auto collect_calls_after_string = [&](const char* str) -> std::vector<uint32_t> {
        std::vector<uint32_t> targets;
        uint32_t srva = find_string_rva(m, str);
        auto xrefs = find_lea_xrefs(m, srva);
        uint32_t text_end = m.text.va + m.text.vsize;
        for (uint32_t xr : xrefs) {
            uint32_t end_scan = std::min<uint32_t>(xr + 0x160, text_end);
            for (uint32_t r = xr; r + 5 <= end_scan; ++r) {
                if (m.base[r] == 0xE8) {
                    int32_t disp = 0;
                    std::memcpy(&disp, m.base + r + 1, 4);
                    int64_t t64 = static_cast<int64_t>(r) + 5 + disp;
                    if (t64 >= 0 && t64 <= UINT32_MAX) {
                        uint32_t t = static_cast<uint32_t>(t64);
                        if (is_text_rva_valid(m, t, 8)) targets.push_back(t);
                    }
                }
            }
        }
        return targets;
    };

    uint32_t text_end = m.text.va + m.text.vsize;
    // Strategy 1: Scan forward from font string XREFs for xmm2 float argument + call rel32
    for (const char* fname : {"HarmonyOS_Sans_SC_Regular.ttf", "HarmonyOS_Sans_SC_Bold.ttf", "NanumGothic-Regular.ttf"}) {
        uint32_t harm_rva = find_string_rva(m, fname);
        auto harm_xrefs = find_lea_xrefs(m, harm_rva);
        for (uint32_t xr : harm_xrefs) {
            uint32_t end_scan = std::min<uint32_t>(xr + 0x160, text_end);
            for (uint32_t r = xr; r + 12 < end_scan; ++r) {
                bool is_xmm2_movaps = (m.base[r] == 0x0F && m.base[r + 1] == 0x28 && (m.base[r + 2] & 0xF8) == 0xD0);
                bool is_xmm2_movss = (m.base[r] == 0xF3 && m.base[r + 1] == 0x0F && m.base[r + 2] == 0x10 && ((m.base[r + 3] & 0x38) == 0x10)) ||
                                     (m.base[r] == 0xF3 && (m.base[r + 1] & 0xF0) == 0x40 && m.base[r + 2] == 0x0F && m.base[r + 3] == 0x10 && ((m.base[r + 4] & 0x38) == 0x10));
                if (is_xmm2_movaps || is_xmm2_movss) {
                    uint32_t call_end = std::min<uint32_t>(r + 24, text_end);
                    for (uint32_t k = r + 3; k + 5 <= call_end; ++k) {
                        if (m.base[k] == 0xE8) {
                            int32_t disp = 0;
                            std::memcpy(&disp, m.base + k + 1, 4);
                            int64_t t64 = static_cast<int64_t>(k) + 5 + disp;
                            if (t64 >= 0 && t64 <= UINT32_MAX) {
                                uint32_t t = static_cast<uint32_t>(t64);
                                if (is_text_rva_valid(m, t, 8) && lookup_rf(m, t) != nullptr) {
                                    return t;
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Strategy 2: intersection of call targets after Regular + Bold + NanumGothic
    auto reg_calls = collect_calls_after_string("HarmonyOS_Sans_SC_Regular.ttf");
    auto bold_calls = collect_calls_after_string("HarmonyOS_Sans_SC_Bold.ttf");
    auto nan_calls = collect_calls_after_string("NanumGothic-Regular.ttf");
    uint32_t best = 0;
    uint32_t best_dist = UINT32_MAX;
    for (uint32_t t : reg_calls) {
        const auto* rf = lookup_rf(m, t);
        if (!is_valid_fn_entry(m, rf) || (rf->EndAddress - rf->BeginAddress) < 0x45) continue;
        bool in_bold = std::find(bold_calls.begin(), bold_calls.end(), t) != bold_calls.end();
        bool in_nan = std::find(nan_calls.begin(), nan_calls.end(), t) != nan_calls.end();
        if (in_bold && in_nan) {
            if (hint_near_rva) {
                uint32_t dist = (t > hint_near_rva) ? (t - hint_near_rva) : (hint_near_rva - t);
                if (dist < best_dist) {
                    best_dist = dist;
                    best = t;
                }
            } else {
                best = t;
            }
        }
    }
    return best;
}

} // namespace

bool parse_module_view(const uint8_t* base, size_t max_bytes, ModuleLayout& out) {
    out = ModuleLayout{};
    if (!base || max_bytes < sizeof(IMAGE_DOS_HEADER)) return false;

    out.base = base;
    auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
    if (dos->e_magic != IMAGE_DOS_SIGNATURE) return false;
    if (dos->e_lfanew < 0 || static_cast<size_t>(dos->e_lfanew) + sizeof(IMAGE_NT_HEADERS64) > max_bytes) {
        return false;
    }

    auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);
    if (nt->Signature != IMAGE_NT_SIGNATURE) return false;
    if (nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC) return false;
    if (nt->OptionalHeader.SizeOfImage == 0 || nt->OptionalHeader.SizeOfImage > max_bytes) return false;
    out.image_size = nt->OptionalHeader.SizeOfImage;
    out.image_base = nt->OptionalHeader.ImageBase;

    size_t sec_off = static_cast<size_t>(dos->e_lfanew) + FIELD_OFFSET(IMAGE_NT_HEADERS64, OptionalHeader) + nt->FileHeader.SizeOfOptionalHeader;
    size_t sec_bytes = static_cast<size_t>(nt->FileHeader.NumberOfSections) * sizeof(IMAGE_SECTION_HEADER);
    if (sec_off > max_bytes || sec_bytes > max_bytes - sec_off) return false;

    auto* sec = reinterpret_cast<const IMAGE_SECTION_HEADER*>(base + sec_off);
    for (WORD i = 0; i < nt->FileHeader.NumberOfSections; ++i) {
        uint32_t va = sec[i].VirtualAddress;
        uint32_t vsize = sec[i].Misc.VirtualSize;
        if (!vsize || va >= out.image_size) continue;
        if (vsize > out.image_size - va) {
            vsize = out.image_size - va;
        }
        char name[9] = {};
        std::memcpy(name, sec[i].Name, 8);
        SectionInfo si{va, vsize};
        if (std::strcmp(name, ".text") == 0) {
            out.text = si;
        } else if (std::strcmp(name, ".data") == 0) {
            out.data = si;
        } else if ((sec[i].Characteristics & IMAGE_SCN_MEM_READ) &&
                   !(sec[i].Characteristics & IMAGE_SCN_MEM_WRITE)) {
            out.ro_sections.push_back(si);
        }
    }

    if (nt->OptionalHeader.NumberOfRvaAndSizes > IMAGE_DIRECTORY_ENTRY_EXCEPTION) {
        const auto& exc = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXCEPTION];
        if (exc.VirtualAddress && exc.Size >= sizeof(IMAGE_RUNTIME_FUNCTION_ENTRY) &&
            is_rva_range_valid(out, exc.VirtualAddress, exc.Size)) {
            out.pdata = reinterpret_cast<const IMAGE_RUNTIME_FUNCTION_ENTRY*>(base + exc.VirtualAddress);
            out.pdata_count = exc.Size / sizeof(IMAGE_RUNTIME_FUNCTION_ENTRY);
        }
    }

    return out.text.va != 0 && out.text.vsize != 0 && out.pdata != nullptr && out.pdata_count > 0;
}

bool parse_module(HMODULE mod, ModuleLayout& out) {
    if (!mod) return false;
    const auto* base = reinterpret_cast<const uint8_t*>(mod);
    // Probe DOS & NT headers cautiously inside mapped module
    auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
    if (dos->e_magic != IMAGE_DOS_SIGNATURE || dos->e_lfanew < 0 || dos->e_lfanew > 0x10000) return false;
    auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);
    if (nt->Signature != IMAGE_NT_SIGNATURE || nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC) return false;
    return parse_module_view(base, nt->OptionalHeader.SizeOfImage, out);
}

uint32_t find_string_rva(const ModuleLayout& m, const char* needle) {
    if (!needle || !needle[0] || !m.base) return 0;
    size_t len = std::strlen(needle) + 1;
    for (const auto& s : m.ro_sections) {
        if (!is_rva_range_valid(m, s.va, s.vsize) || s.vsize < len) continue;
        const uint8_t* p = m.base + s.va;
        const uint8_t* end = p + s.vsize - len;
        for (const uint8_t* cur = p; cur <= end; ++cur) {
            if (cur[0] == static_cast<uint8_t>(needle[0]) &&
                (cur == p || cur[-1] == 0) &&
                std::memcmp(cur, needle, len) == 0) {
                return static_cast<uint32_t>(cur - m.base);
            }
        }
    }
    return 0;
}

std::vector<uint32_t> find_lea_xrefs(const ModuleLayout& m, uint32_t target_rva) {
    std::vector<uint32_t> hits;
    if (!target_rva || !is_text_rva_valid(m, m.text.va, m.text.vsize)) return hits;
    const uint8_t* p = m.base + m.text.va;
    uint32_t n = m.text.vsize;
    for (uint32_t i = 0; i + 7 <= n; ++i) {
        uint8_t b0 = p[i];
        uint8_t b1 = p[i + 1];
        if ((b0 == 0x48 || b0 == 0x4C) && b1 == 0x8D) {
            uint8_t modrm = p[i + 2];
            if ((modrm & 0xC7) == 0x05) {
                int32_t disp = 0;
                std::memcpy(&disp, p + i + 3, 4);
                uint32_t insn_rva = m.text.va + i;
                int64_t ea = static_cast<int64_t>(insn_rva) + 7 + disp;
                if (ea == static_cast<int64_t>(target_rva)) {
                    hits.push_back(insn_rva);
                }
            }
        }
    }
    return hits;
}

std::vector<uint32_t> find_call_xrefs(const ModuleLayout& m, uint32_t target_rva) {
    std::vector<uint32_t> hits;
    if (!target_rva || !is_text_rva_valid(m, m.text.va, m.text.vsize)) return hits;
    const uint8_t* p = m.base + m.text.va;
    uint32_t n = m.text.vsize;
    for (uint32_t i = 0; i + 5 <= n; ++i) {
        if (p[i] == 0xE8) {
            int32_t disp = 0;
            std::memcpy(&disp, p + i + 1, 4);
            uint32_t insn_rva = m.text.va + i;
            int64_t ea = static_cast<int64_t>(insn_rva) + 5 + disp;
            if (ea == static_cast<int64_t>(target_rva)) {
                hits.push_back(insn_rva);
            }
        }
    }
    return hits;
}

const IMAGE_RUNTIME_FUNCTION_ENTRY* lookup_rf(const ModuleLayout& m, uint32_t rva) {
    if (!m.pdata || m.pdata_count == 0) return nullptr;
    size_t lo = 0, hi = m.pdata_count;
    while (lo < hi) {
        size_t mid = lo + (hi - lo) / 2;
        const auto& e = m.pdata[mid];
        if (rva < e.BeginAddress) hi = mid;
        else if (rva >= e.EndAddress) lo = mid + 1;
        else return &e;
    }
    return nullptr;
}

const IMAGE_RUNTIME_FUNCTION_ENTRY* get_top_function(const ModuleLayout& m, uint32_t rva) {
    const IMAGE_RUNTIME_FUNCTION_ENTRY* rf = lookup_rf(m, rva);
    int guard = 0;
    while (rf && guard++ < 16) {
        if (!is_rva_range_valid(m, rf->UnwindInfoAddress, 4)) return nullptr;
        const uint8_t* uw = m.base + rf->UnwindInfoAddress;
        uint8_t flags = uw[0] >> 3;
        if (!(flags & 0x04)) {
            return is_valid_fn_entry(m, rf) ? rf : nullptr;
        }
        uint8_t count_of_codes = uw[2];
        size_t chain_off = 4 + ((static_cast<size_t>(count_of_codes) + 1) & ~size_t(1)) * 2;
        if (!is_rva_range_valid(m, rf->UnwindInfoAddress, chain_off + sizeof(IMAGE_RUNTIME_FUNCTION_ENTRY))) {
            return nullptr;
        }
        rf = reinterpret_cast<const IMAGE_RUNTIME_FUNCTION_ENTRY*>(uw + chain_off);
    }
    return is_valid_fn_entry(m, rf) ? rf : nullptr;
}

LanguageSupportTargets discover_language_support(const ModuleLayout& m) {
    LanguageSupportTargets out{};
    if (!is_text_rva_valid(m, m.text.va, m.text.vsize)) return out;

    uint32_t gs_rva = find_string_rva(m, "General Settings");
    auto xrefs = find_lea_xrefs(m, gs_rva);
    if (xrefs.empty()) return out;

    const IMAGE_RUNTIME_FUNCTION_ENTRY* pref_fn = nullptr;
    uint32_t prefs_vec_rva = 0;
    uint32_t sar_rva = 0;
    const uint8_t* p = m.base;

    for (uint32_t xr : xrefs) {
        const IMAGE_RUNTIME_FUNCTION_ENTRY* cand_fn = get_top_function(m, xr);
        if (!is_valid_fn_entry(m, cand_fn)) continue;
        for (uint32_t rva = cand_fn->BeginAddress; rva + 20 < cand_fn->EndAddress; ++rva) {
            if (p[rva] == 0x48 && p[rva + 1] == 0x8B && p[rva + 2] == 0x15 &&
                p[rva + 7] == 0x48 && p[rva + 8] == 0x8B && p[rva + 9] == 0x0D) {
                uint32_t inner_end = std::min<uint32_t>(rva + 28, cand_fn->EndAddress);
                for (uint32_t k = rva + 14; k + 4 <= inner_end; ++k) {
                    if (p[k] == 0x48 && p[k + 1] == 0xC1 && p[k + 2] == 0xFA && p[k + 3] == 0x02) {
                        int32_t d_last = 0, d_first = 0;
                        std::memcpy(&d_last, p + rva + 3, 4);
                        std::memcpy(&d_first, p + rva + 10, 4);
                        int64_t addr_last = static_cast<int64_t>(rva) + 7 + d_last;
                        int64_t addr_first = static_cast<int64_t>(rva) + 14 + d_first;
                        if (addr_last == addr_first + 8 &&
                            addr_first >= 0 && addr_first <= UINT32_MAX &&
                            is_data_rva_valid(m, static_cast<uint32_t>(addr_first), 24)) {
                            pref_fn = cand_fn;
                            prefs_vec_rva = static_cast<uint32_t>(addr_first);
                            sar_rva = k;
                            break;
                        }
                    }
                }
                if (prefs_vec_rva) break;
            }
        }
        if (prefs_vec_rva) break;
    }

    if (!pref_fn || !prefs_vec_rva) return out;
    out.pref_fn_begin = pref_fn->BeginAddress;
    out.pref_fn_end = pref_fn->EndAddress;
    out.prefs_vec_rva = prefs_vec_rva;

    uint32_t call_scan_end = std::min<uint32_t>(sar_rva + 32, pref_fn->EndAddress);
    for (uint32_t rva = sar_rva; rva + 5 <= call_scan_end; ++rva) {
        if (p[rva] == 0xE8) {
            int32_t disp = 0;
            std::memcpy(&disp, p + rva + 1, 4);
            int64_t t64 = static_cast<int64_t>(rva) + 5 + disp;
            if (t64 >= 0 && t64 <= UINT32_MAX) {
                uint32_t target = static_cast<uint32_t>(t64);
                if (is_text_rva_valid(m, target, 4) && lookup_rf(m, target) != nullptr) {
                    out.get_lang_info_rva = target;
                    break;
                }
            }
        }
    }
    return out;
}

ImGuiHookTargets discover_imgui_hooks(const ModuleLayout& m) {
    ImGuiHookTargets out{};
    if (!is_text_rva_valid(m, m.text.va, m.text.vsize)) return out;

    static const uint8_t kWrapMask[8] = {0x00, 0x00, 0x00, 0x00, 0x06, 0x50, 0x00, 0x88};
    uint32_t mask_rva = 0;
    const uint8_t* tp = m.base + m.text.va;
    for (uint32_t i = 0; i + 8 <= m.text.vsize; ++i) {
        if (tp[i] == 0x00 && tp[i + 4] == 0x06 && std::memcmp(tp + i, kWrapMask, 8) == 0) {
            mask_rva = m.text.va + i;
            break;
        }
    }

    if (mask_rva) {
        const auto* wrap_fn = get_top_function(m, mask_rva);
        if (is_valid_fn_entry(m, wrap_fn)) {
            out.wrap_rva = wrap_fn->BeginAddress;
            auto callers = find_call_xrefs(m, out.wrap_rva);
            out.wrap_caller_count = callers.size();
            std::vector<uint32_t> unique_fns;
            for (uint32_t crva : callers) {
                const auto* cfn = get_top_function(m, crva);
                if (!is_valid_fn_entry(m, cfn)) continue;
                if (std::find(unique_fns.begin(), unique_fns.end(), cfn->BeginAddress) == unique_fns.end()) {
                    unique_fns.push_back(cfn->BeginAddress);
                }
            }
            out.wrap_unique_fn_count = unique_fns.size();
            uint32_t text_end = m.text.va + m.text.vsize;
            auto has_10000 = [&](uint32_t b) {
                uint32_t scan_end = std::min<uint32_t>(b + 0x800, text_end);
                for (uint32_t r = b; r + 5 <= scan_end; ++r) {
                    if (m.base[r] == 0x3D && m.base[r + 1] == 0x10 && m.base[r + 2] == 0x27 &&
                        m.base[r + 3] == 0x00 && m.base[r + 4] == 0x00) {
                        return true;
                    }
                }
                return false;
            };
            for (uint32_t b : unique_fns) {
                if (has_10000(b)) {
                    if (!out.render_rva) out.render_rva = b;
                } else {
                    if (!out.calc_rva) out.calc_rva = b;
                }
            }
        }
    }

    out.add_font_rva = find_add_font_rva(m, out.wrap_rva);
    return out;
}

LanguageCodeTargets discover_language_code_hooks(const ModuleLayout& m) {
    LanguageCodeTargets out{};
    if (!is_text_rva_valid(m, m.text.va, m.text.vsize)) return out;
    uint32_t text_end = m.text.va + m.text.vsize;

    // 1. GUI_App::current_language_code_safe via "th_TH" XREF
    uint32_t th_rva = find_string_rva(m, "th_TH");
    auto th_xrefs = find_lea_xrefs(m, th_rva);
    for (uint32_t tx : th_xrefs) {
        const auto* fn = get_top_function(m, tx);
        if (!is_valid_fn_entry(m, fn)) continue;

        uint32_t en_us_rva = find_string_rva(m, "en_US");
        auto en_xrefs = find_lea_xrefs(m, en_us_rva);
        uint32_t search_end = std::min<uint32_t>(fn->EndAddress + 0x800, text_end);
        uint32_t wx_assign_rva = 0;

        for (uint32_t xr : en_xrefs) {
            if (xr >= fn->BeginAddress && xr < search_end) {
                uint32_t k_end = std::min<uint32_t>(xr + 24, text_end);
                for (uint32_t k = xr + 7; k + 5 <= k_end; ++k) {
                    if (m.base[k] == 0xE8) {
                        int32_t disp = 0;
                        std::memcpy(&disp, m.base + k + 1, 4);
                        int64_t t64 = static_cast<int64_t>(k) + 5 + disp;
                        if (t64 >= 0 && t64 <= UINT32_MAX) {
                            uint32_t target = static_cast<uint32_t>(t64);
                            if (is_text_rva_valid(m, target, 4) && lookup_rf(m, target) != nullptr) {
                                wx_assign_rva = target;
                                break;
                            }
                        }
                    }
                }
                if (wx_assign_rva) break;
            }
        }
        if (wx_assign_rva) {
            out.current_lang_safe_rva = fn->BeginAddress;
            out.wx_string_assign_rva = wx_assign_rva;
            break;
        }
    }

    // 2. ImGuiWrapper::set_language via "Switching wxLocales to %1%" + Greek glyph range sequence
    uint32_t sw_rva = find_string_rva(m, "Switching wxLocales to %1%");
    auto sw_xrefs = find_lea_xrefs(m, sw_rva);
    if (!sw_xrefs.empty()) {
        const auto* load_fn = get_top_function(m, sw_xrefs[0]);
        if (is_valid_fn_entry(m, load_fn)) {
            static const uint16_t kGreekSeq[] = {0x0370, 0x03FF, 0x2000, 0x206F};
            uint32_t greek_rva = 0;
            for (const auto& s : m.ro_sections) {
                if (!is_rva_range_valid(m, s.va, s.vsize) || s.vsize < sizeof(kGreekSeq)) continue;
                for (uint32_t off = 0; off + sizeof(kGreekSeq) <= s.vsize; off += 2) {
                    if (std::memcmp(m.base + s.va + off, kGreekSeq, sizeof(kGreekSeq)) == 0) {
                        greek_rva = s.va + off;
                        break;
                    }
                }
                if (greek_rva) break;
            }
            if (greek_rva) {
                for (uint32_t back = 0; back <= 16 && back <= greek_rva; back += 2) {
                    auto gxrefs = find_lea_xrefs(m, greek_rva - back);
                    if (!gxrefs.empty()) {
                        const auto* setlang_fn = get_top_function(m, gxrefs[0]);
                        if (is_valid_fn_entry(m, setlang_fn)) {
                            out.imgui_set_lang_rva = setlang_fn->BeginAddress;
                        }
                        break;
                    }
                }
            }
        }
    }

    return out;
}

uint32_t discover_text_configuration_offset(const ModuleLayout& m, uint32_t begin, uint32_t end) {
    if (end <= begin || !is_text_rva_valid(m, begin, end - begin)) return 0;
    uint32_t verified = 0;
    for (uint32_t r = begin; r + 3 <= end; ++r) {
        if (m.base[r] != 0xFF || m.base[r + 1] != 0x50 || m.base[r + 2] != 0x18) continue;
        // There are several get_text_configuration calls. Earlier results need not
        // access text at all; continue until a returned-string layout is established.
        for (uint32_t k = r + 3; k < r + 16 && k + 7 <= end; ++k) {
            if (m.base[k] != 0x48 || m.base[k + 1] != 0x8D || (m.base[k + 2] & 0xC7) != 0x80) continue;
            unsigned dst = (m.base[k + 2] >> 3) & 7;
            if (dst == 4) continue; // SIB forms need a separate decoder, never guess.
            uint32_t offset = 0;
            std::memcpy(&offset, m.base + k + 3, 4);
            if (offset < 0x40 || offset > 0x400 || offset % alignof(void*) != 0) continue;
            bool length_read = false, capacity_check = false;
            for (uint32_t q = k + 7; q < k + 32 && q + 4 <= end; ++q) {
                if ((m.base[q] == 0x48 || m.base[q] == 0x4C) && m.base[q + 1] == 0x8B &&
                    (m.base[q + 2] & 0xC7) == (0x40 | dst) && m.base[q + 3] == 0x10) length_read = true;
                if (q + 5 <= end && m.base[q] == 0x48 && m.base[q + 1] == 0x83 &&
                    m.base[q + 2] == (0x78 | dst) && m.base[q + 3] == 0x18 && m.base[q + 4] == 0x10) capacity_check = true;
            }
            if (length_read && capacity_check) {
                if (verified && verified != offset) return 0; // Ambiguous layouts decline.
                verified = offset;
            }
        }
    }
    return verified;
}

TextToolTargets discover_text_tool_hooks(const ModuleLayout& m, uint32_t add_font_file_rva) {
    TextToolTargets out{};
    if (!is_text_rva_valid(m, m.text.va, m.text.vsize)) return out;
    uint32_t text_end = m.text.va + m.text.vsize;

    // 1. ImFontAtlas::AddFontFromMemoryTTF via GLGizmoText::draw_text_input ("Embossed text...")
    if (add_font_file_rva) {
        uint32_t emb_rva = find_string_rva(m, "Embossed text cannot contain only white spaces.");
        auto emb_xrefs = find_lea_xrefs(m, emb_rva);
        for (uint32_t xr : emb_xrefs) {
            const auto* draw_fn = get_top_function(m, xr);
            if (!is_valid_fn_entry(m, draw_fn)) continue;
            for (uint32_t r = draw_fn->BeginAddress; r + 5 <= draw_fn->EndAddress; ++r) {
                if (m.base[r] != 0xE8) continue;
                int32_t disp = 0;
                std::memcpy(&disp, m.base + r + 1, 4);
                int64_t t64 = static_cast<int64_t>(r) + 5 + disp;
                if (t64 < 0 || t64 > UINT32_MAX) continue;
                uint32_t sub = static_cast<uint32_t>(t64);
                const auto* sub_fn = lookup_rf(m, sub);
                if (!is_valid_fn_entry(m, sub_fn) || sub_fn->BeginAddress != sub) continue;
                if ((sub_fn->EndAddress - sub_fn->BeginAddress) < 0x200) continue;

                // StyleManager::create_imgui_font calls AddFontFromMemoryTTF >= 2 times near add_font_file_rva
                struct MemCand { uint32_t rva; int count; int64_t dist; };
                std::vector<MemCand> cands;
                for (uint32_t sr = sub_fn->BeginAddress; sr + 5 <= sub_fn->EndAddress; ++sr) {
                    if (m.base[sr] != 0xE8) continue;
                    int32_t sdisp = 0;
                    std::memcpy(&sdisp, m.base + sr + 1, 4);
                    int64_t st64 = static_cast<int64_t>(sr) + 5 + sdisp;
                    if (st64 < 0 || st64 > UINT32_MAX) continue;
                    uint32_t st = static_cast<uint32_t>(st64);
                    if (st == add_font_file_rva) continue;
                    int64_t delta = static_cast<int64_t>(st) - static_cast<int64_t>(add_font_file_rva);
                    if (delta < 0) delta = -delta;
                    if (delta >= 0x3000) continue;
                    const auto* mfn = lookup_rf(m, st);
                    if (!is_valid_fn_entry(m, mfn) || mfn->BeginAddress != st) continue;
                    if ((mfn->EndAddress - mfn->BeginAddress) >= 0x300) continue;
                    bool found = false;
                    for (auto& c : cands) {
                        if (c.rva == st) { ++c.count; found = true; break; }
                    }
                    if (!found) cands.push_back({st, 1, delta});
                }
                int64_t best_dist = INT64_MAX;
                for (const auto& c : cands) {
                    if (c.count >= 2 && c.dist < best_dist) {
                        best_dist = c.dist;
                        out.add_font_mem_rva = c.rva;
                    }
                }
                if (out.add_font_mem_rva) break;
            }
            if (out.add_font_mem_rva) break;
        }
    }

    // 2. TextDataBase RTTI -> vtable[1] (create_shape), vtable[3] (get_text_configuration), Emboss::text2vshapes
    uint32_t td_name_rva = 0;
    for (const char* td_name : {".?AVTextDataBase@GUI@Slic3r@@", ".?AUTextDataBase@GUI@Slic3r@@"}) {
        size_t len = std::strlen(td_name) + 1;
        auto scan_sec = [&](const SectionInfo& s) -> uint32_t {
            if (!is_rva_range_valid(m, s.va, s.vsize) || s.vsize < len) return 0;
            const uint8_t* p = m.base + s.va;
            const uint8_t* end = p + s.vsize - len;
            for (const uint8_t* cur = p; cur <= end; ++cur) {
                if (cur[0] == '.' && std::memcmp(cur, td_name, len) == 0) {
                    return static_cast<uint32_t>(cur - m.base);
                }
            }
            return 0;
        };
        if (m.data.va) td_name_rva = scan_sec(m.data);
        if (!td_name_rva) {
            for (const auto& s : m.ro_sections) {
                td_name_rva = scan_sec(s);
                if (td_name_rva) break;
            }
        }
        if (td_name_rva) break;
    }

    if (td_name_rva >= 16) {
        uint32_t td_rva = td_name_rva - 16;
        uint64_t runtime_base = reinterpret_cast<uint64_t>(m.base);
        for (const auto& s : m.ro_sections) {
            if (!is_rva_range_valid(m, s.va, s.vsize) || s.vsize < 20) continue;
            for (uint32_t off = 12; off + 8 <= s.vsize; off += 4) {
                uint32_t val = 0;
                std::memcpy(&val, m.base + s.va + off, 4);
                if (val != td_rva) continue;
                uint32_t col_rva = s.va + off - 12;
                uint32_t sig = 0, mem_off = 0, cd_off = 0;
                std::memcpy(&sig, m.base + col_rva, 4);
                std::memcpy(&mem_off, m.base + col_rva + 4, 4);
                std::memcpy(&cd_off, m.base + col_rva + 8, 4);
                if (sig != 1 || mem_off != 0 || cd_off != 0) continue;

                // Locate vtable referencing CompleteObjectLocator right before slot[0]
                for (const auto& vs : m.ro_sections) {
                    if (!is_rva_range_valid(m, vs.va, vs.vsize) || vs.vsize < 40) continue;
                    for (uint32_t voff = 0; voff + 40 <= vs.vsize; voff += 8) {
                        uint64_t q = 0;
                        std::memcpy(&q, m.base + vs.va + voff, 8);
                        if (q != runtime_base + col_rva && !(m.image_base && q == m.image_base + col_rva)) continue;

                        auto ptr_to_text_rva = [&](uint64_t pval) -> uint32_t {
                            uint32_t r = 0;
                            if (pval >= runtime_base && pval - runtime_base < m.image_size) {
                                r = static_cast<uint32_t>(pval - runtime_base);
                            } else if (m.image_base && pval >= m.image_base && pval - m.image_base < m.image_size) {
                                r = static_cast<uint32_t>(pval - m.image_base);
                            }
                            return is_text_rva_valid(m, r, 4) ? r : 0;
                        };

                        uint64_t s1 = 0, s3 = 0;
                        std::memcpy(&s1, m.base + vs.va + voff + 16, 8); // vtable[1]
                        std::memcpy(&s3, m.base + vs.va + voff + 32, 8); // vtable[3]
                        uint32_t r1 = ptr_to_text_rva(s1);
                        uint32_t r3 = ptr_to_text_rva(s3);
                        const auto* fn1 = lookup_rf(m, r1);
                        const auto* fn3 = lookup_rf(m, r3);
                        if (is_valid_fn_entry(m, fn1) && fn1->BeginAddress == r1 &&
                            is_valid_fn_entry(m, fn3) && fn3->BeginAddress == r3) {
                            out.text_create_shape_rva = r1;
                            out.text_get_cfg_rva = r3;
                            break;
                        }
                    }
                    if (out.text_create_shape_rva) break;
                }
                if (out.text_create_shape_rva) break;
            }
            if (out.text_create_shape_rva) break;
        }
    }

    if (out.text_create_shape_rva) {
        const auto* cfn = lookup_rf(m, out.text_create_shape_rva);
        if (is_valid_fn_entry(m, cfn)) {
            struct CallStat { uint32_t rva; uint32_t size; int count; };
            std::vector<CallStat> stats;
            for (uint32_t r = cfn->BeginAddress; r + 5 <= cfn->EndAddress; ++r) {
                if (m.base[r] != 0xE8) continue;
                int32_t disp = 0;
                std::memcpy(&disp, m.base + r + 1, 4);
                int64_t t64 = static_cast<int64_t>(r) + 5 + disp;
                if (t64 < 0 || t64 > UINT32_MAX) continue;
                uint32_t target = static_cast<uint32_t>(t64);
                const auto* trf = lookup_rf(m, target);
                if (!is_valid_fn_entry(m, trf) || trf->BeginAddress != target) continue;
                uint32_t sz = trf->EndAddress - trf->BeginAddress;
                if (sz < 0x600) continue;
                bool found = false;
                for (auto& st : stats) {
                    if (st.rva == target) { ++st.count; found = true; break; }
                }
                if (!found) stats.push_back({target, sz, 1});
            }
            uint32_t best_size = 0;
            for (const auto& st : stats) {
                if (st.count >= 2 && st.size > best_size) {
                    best_size = st.size;
                    out.text2vshapes_rva = st.rva;
                }
            }
        }
    }

    // 3. Emboss::create_all_char_mesh via "error: input_text.size() != shape.shapes_with_ids.size()"
    uint32_t mismatch_rva = find_string_rva(m, "error: input_text.size() != shape.shapes_with_ids.size()");
    auto mm_xrefs = find_lea_xrefs(m, mismatch_rva);
    if (!mm_xrefs.empty()) {
        const auto* mesh_fn = get_top_function(m, mm_xrefs[0]);
        if (is_valid_fn_entry(m, mesh_fn)) {
            out.create_all_char_mesh_rva = mesh_fn->BeginAddress;
            out.text_cfg_text_offset = discover_text_configuration_offset(m, mesh_fn->BeginAddress, mesh_fn->EndAddress);
        }
    }

    // 4. BambuStudio.dll std::string::assign(ptr, len) after `mov r8d, 20` + `"support_backup_fonts"`
    uint32_t sbf_rva = find_string_rva(m, "support_backup_fonts");
    auto sbf_xrefs = find_lea_xrefs(m, sbf_rva);
    for (uint32_t xr : sbf_xrefs) {
        bool has_len20 = false;
        uint32_t w_start = (xr >= 16) ? (xr - 16) : xr;
        uint32_t w_end = std::min<uint32_t>(xr + 16, text_end);
        for (uint32_t p = w_start; p + 6 <= w_end; ++p) {
            if (m.base[p] == 0x41 && m.base[p + 1] == 0xB8 &&
                m.base[p + 2] == 0x14 && m.base[p + 3] == 0x00 &&
                m.base[p + 4] == 0x00 && m.base[p + 5] == 0x00) {
                has_len20 = true;
                break;
            }
        }
        if (!has_len20) continue;
        uint32_t k_end = std::min<uint32_t>(xr + 24, text_end);
        for (uint32_t k = xr + 7; k + 5 <= k_end; ++k) {
            if (m.base[k] == 0xE8) {
                int32_t disp = 0;
                std::memcpy(&disp, m.base + k + 1, 4);
                int64_t t64 = static_cast<int64_t>(k) + 5 + disp;
                if (t64 >= 0 && t64 <= UINT32_MAX) {
                    uint32_t t = static_cast<uint32_t>(t64);
                    const auto* afn = lookup_rf(m, t);
                    if (is_valid_fn_entry(m, afn) && afn->BeginAddress == t && (afn->EndAddress - afn->BeginAddress) <= 0x180) {
                        out.std_string_assign_rva = t;
                        break;
                    }
                }
            }
        }
        if (out.std_string_assign_rva) break;
    }

    (void)text_end;
    return out;
}

} // namespace bambu_ar
