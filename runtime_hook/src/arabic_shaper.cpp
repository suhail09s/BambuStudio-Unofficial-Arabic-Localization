#include "arabic_shaper.hpp"

#include <algorithm>
#include <cstdint>
#include <vector>

namespace bambu_ar {

namespace {

struct ArabicForms {
    uint16_t isolated;
    uint16_t final_form;
    uint16_t initial;
    uint16_t medial;
};

// Standard Arabic letters U+0621 .. U+064A
// 0 = form does not exist (non-left-joining)
const ArabicForms* get_arabic_forms(uint32_t cp) {
    static const ArabicForms kBaseTable[] = {
        /* 0621 HAMZA */               {0xFE80, 0x0000, 0x0000, 0x0000},
        /* 0622 ALEF MADDA */          {0xFE81, 0xFE82, 0x0000, 0x0000},
        /* 0623 ALEF HAMZA ABOVE */    {0xFE83, 0xFE84, 0x0000, 0x0000},
        /* 0624 WAW HAMZA */           {0xFE85, 0xFE86, 0x0000, 0x0000},
        /* 0625 ALEF HAMZA BELOW */    {0xFE87, 0xFE88, 0x0000, 0x0000},
        /* 0626 YEH HAMZA */           {0xFE89, 0xFE8A, 0xFE8B, 0xFE8C},
        /* 0627 ALEF */                {0xFE8D, 0xFE8E, 0x0000, 0x0000},
        /* 0628 BEH */                 {0xFE8F, 0xFE90, 0xFE91, 0xFE92},
        /* 0629 TEH MARBUTA */         {0xFE93, 0xFE94, 0x0000, 0x0000},
        /* 062A TEH */                 {0xFE95, 0xFE96, 0xFE97, 0xFE98},
        /* 062B THEH */                {0xFE99, 0xFE9A, 0xFE9B, 0xFE9C},
        /* 062C JEEM */                {0xFE9D, 0xFE9E, 0xFE9F, 0xFEA0},
        /* 062D HAH */                 {0xFEA1, 0xFEA2, 0xFEA3, 0xFEA4},
        /* 062E KHAH */                {0xFEA5, 0xFEA6, 0xFEA7, 0xFEA8},
        /* 062F DAL */                 {0xFEA9, 0xFEAA, 0x0000, 0x0000},
        /* 0630 THAL */                {0xFEAB, 0xFEAC, 0x0000, 0x0000},
        /* 0631 REH */                 {0xFEAD, 0xFEAE, 0x0000, 0x0000},
        /* 0632 ZAIN */                {0xFEAF, 0xFEB0, 0x0000, 0x0000},
        /* 0633 SEEN */                {0xFEB1, 0xFEB2, 0xFEB3, 0xFEB4},
        /* 0634 SHEEN */               {0xFEB5, 0xFEB6, 0xFEB7, 0xFEB8},
        /* 0635 SAD */                 {0xFEB9, 0xFEBA, 0xFEBB, 0xFEBC},
        /* 0636 DAD */                 {0xFEBD, 0xFEBE, 0xFEBF, 0xFEC0},
        /* 0637 TAH */                 {0xFEC1, 0xFEC2, 0xFEC3, 0xFEC4},
        /* 0638 ZAH */                 {0xFEC5, 0xFEC6, 0xFEC7, 0xFEC8},
        /* 0639 AIN */                 {0xFEC9, 0xFECA, 0xFECB, 0xFECC},
        /* 063A GHAIN */               {0xFECD, 0xFECE, 0xFECF, 0xFED0},
        /* 063B..063F unused */        {0,0,0,0},{0,0,0,0},{0,0,0,0},{0,0,0,0},{0,0,0,0},
        /* 0640 TATWEEL */             {0x0640, 0x0640, 0x0640, 0x0640},
        /* 0641 FEH */                 {0xFED1, 0xFED2, 0xFED3, 0xFED4},
        /* 0642 QAF */                 {0xFED5, 0xFED6, 0xFED7, 0xFED8},
        /* 0643 KAF */                 {0xFED9, 0xFEDA, 0xFEDB, 0xFEDC},
        /* 0644 LAM */                 {0xFEDD, 0xFEDE, 0xFEDF, 0xFEE0},
        /* 0645 MEEM */                {0xFEE1, 0xFEE2, 0xFEE3, 0xFEE4},
        /* 0646 NOON */                {0xFEE5, 0xFEE6, 0xFEE7, 0xFEE8},
        /* 0647 HEH */                 {0xFEE9, 0xFEEA, 0xFEEB, 0xFEEC},
        /* 0648 WAW */                 {0xFEED, 0xFEEE, 0x0000, 0x0000},
        /* 0649 ALEF MAKSURA */        {0xFEEF, 0xFEF0, 0x0000, 0x0000},
        /* 064A YEH */                 {0xFEF1, 0xFEF2, 0xFEF3, 0xFEF4},
    };
    if (cp >= 0x0621 && cp <= 0x064A) {
        const ArabicForms& f = kBaseTable[cp - 0x0621];
        return f.isolated ? &f : nullptr;
    }
    static const ArabicForms kAlefWasla = {0xFB50, 0xFB51, 0x0000, 0x0000};
    static const ArabicForms kPeh       = {0xFB56, 0xFB57, 0xFB58, 0xFB59};
    static const ArabicForms kTcheh     = {0xFB7A, 0xFB7B, 0xFB7C, 0xFB7D};
    static const ArabicForms kJeh       = {0xFB8A, 0xFB8B, 0x0000, 0x0000};
    static const ArabicForms kKeheh     = {0xFB8E, 0xFB8F, 0xFB90, 0xFB91};
    static const ArabicForms kGaf       = {0xFB92, 0xFB93, 0xFB94, 0xFB95};
    static const ArabicForms kFarsiYeh  = {0xFBFC, 0xFBFD, 0xFBFE, 0xFBFF};
    switch (cp) {
        case 0x0671: return &kAlefWasla;
        case 0x067E: return &kPeh;
        case 0x0686: return &kTcheh;
        case 0x0698: return &kJeh;
        case 0x06A9: return &kKeheh;
        case 0x06AF: return &kGaf;
        case 0x06CC: return &kFarsiYeh;
        default: return nullptr;
    }
}

bool is_transparent_mark(uint32_t cp) {
    return (cp >= 0x064B && cp <= 0x065F) || cp == 0x0670 ||
           (cp >= 0x06D6 && cp <= 0x06ED) || cp == 0x0610 ||
           (cp >= 0x0610 && cp <= 0x061A);
}

bool joins_right(uint32_t cp) {
    const ArabicForms* f = get_arabic_forms(cp);
    return f && f->final_form != 0;
}

bool joins_left(uint32_t cp) {
    const ArabicForms* f = get_arabic_forms(cp);
    return f && f->initial != 0;
}

uint16_t lam_alef_ligature(uint32_t alef_cp, bool prev_joins_left) {
    switch (alef_cp) {
        case 0x0622: return prev_joins_left ? 0xFEF6 : 0xFEF5;
        case 0x0623: return prev_joins_left ? 0xFEF8 : 0xFEF7;
        case 0x0625: return prev_joins_left ? 0xFEFA : 0xFEF9;
        case 0x0627: return prev_joins_left ? 0xFEFC : 0xFEFB;
        default: return 0;
    }
}

bool is_arabic_cp(uint32_t cp) {
    return (cp >= 0x0600 && cp <= 0x06FF) ||
           (cp >= 0x0750 && cp <= 0x077F) ||
           (cp >= 0x08A0 && cp <= 0x08FF) ||
           (cp >= 0xFB50 && cp <= 0xFDFF) ||
           (cp >= 0xFE70 && cp <= 0xFEFF);
}

enum class BidiType : uint8_t {
    L,   // Strong Left-to-Right
    AL,  // Arabic Letter (Strong RTL)
    R,   // Strong Right-to-Left
    EN,  // European Number
    AN,  // Arabic-Indic Number
    ES,  // European Separator (+ -)
    ET,  // European Terminator (% $ °)
    CS,  // Common Separator (. , : /)
    WS,  // Whitespace
    ON,  // Other Neutral
};

BidiType classify_cp(uint32_t cp) {
    if (cp == 0x200E) return BidiType::L;
    if (cp == 0x200F) return BidiType::R;
    if (cp >= 0x0660 && cp <= 0x0669) return BidiType::AN;
    if (cp >= 0x06F0 && cp <= 0x06F9) return BidiType::EN;
    if (is_arabic_cp(cp)) {
        if (cp == 0x060C || cp == 0x061B || cp == 0x061F) return BidiType::ON;
        return BidiType::AL;
    }
    if (cp >= '0' && cp <= '9') return BidiType::EN;
    if (cp == '+' || cp == '-') return BidiType::ES;
    if (cp == '%' || cp == '$' || cp == 0x00B0 || cp == '#') return BidiType::ET;
    if (cp == '.' || cp == ',' || cp == ':' || cp == '/') return BidiType::CS;
    if (cp == ' ' || cp == '\t') return BidiType::WS;
    if ((cp >= 'A' && cp <= 'Z') || (cp >= 'a' && cp <= 'z') ||
        (cp >= 0x00C0 && cp <= 0x02AF) || (cp >= 0x0370 && cp <= 0x052F) ||
        (cp >= 0x1E00 && cp <= 0x1FFF) || (cp >= 0x3040 && cp <= 0x9FFF) ||
        (cp >= 0xAC00 && cp <= 0xD7AF)) {
        return BidiType::L;
    }
    return BidiType::ON;
}

uint32_t mirror_bracket(uint32_t cp) {
    switch (cp) {
        case '(': return ')';
        case ')': return '(';
        case '[': return ']';
        case ']': return '[';
        case '{': return '}';
        case '}': return '{';
        case '<': return '>';
        case '>': return '<';
        case 0x00AB: return 0x00BB;
        case 0x00BB: return 0x00AB;
        default: return cp;
    }
}

void append_utf8(std::string& out, uint32_t cp) {
    if (cp < 0x80) {
        out.push_back(static_cast<char>(cp));
    } else if (cp < 0x800) {
        out.push_back(static_cast<char>(0xC0 | (cp >> 6)));
        out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
    } else if (cp < 0x10000) {
        out.push_back(static_cast<char>(0xE0 | (cp >> 12)));
        out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
        out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
    } else {
        out.push_back(static_cast<char>(0xF0 | (cp >> 18)));
        out.push_back(static_cast<char>(0x80 | ((cp >> 12) & 0x3F)));
        out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
        out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
    }
}

struct CharItem {
    uint32_t cp;
    bool colored;
    BidiType type;
    uint8_t level;
};

uint32_t decode_utf8_step(const char*& p, const char* end) {
    uint8_t b0 = static_cast<uint8_t>(*p++);
    if (b0 < 0x80) return b0;
    if ((b0 & 0xE0) == 0xC0 && p < end) {
        uint8_t b1 = static_cast<uint8_t>(*p++);
        return ((b0 & 0x1F) << 6) | (b1 & 0x3F);
    }
    if ((b0 & 0xF0) == 0xE0 && p + 1 < end) {
        uint8_t b1 = static_cast<uint8_t>(*p++);
        uint8_t b2 = static_cast<uint8_t>(*p++);
        return ((b0 & 0x0F) << 12) | ((b1 & 0x3F) << 6) | (b2 & 0x3F);
    }
    if ((b0 & 0xF8) == 0xF0 && p + 2 < end) {
        uint8_t b1 = static_cast<uint8_t>(*p++);
        uint8_t b2 = static_cast<uint8_t>(*p++);
        uint8_t b3 = static_cast<uint8_t>(*p++);
        return ((b0 & 0x07) << 18) | ((b1 & 0x3F) << 12) | ((b2 & 0x3F) << 6) | (b3 & 0x3F);
    }
    return 0xFFFD;
}

void process_line(const char* begin, const char* end, bool allow_color_markers, std::string& out) {
    if (begin >= end) return;

    // 1. Decode UTF-8 + extract color marker spans
    std::vector<CharItem> logical;
    logical.reserve(static_cast<size_t>(end - begin));
    bool cur_colored = false;
    bool has_arabic = false;

    const char* p = begin;
    while (p < end) {
        uint32_t cp = decode_utf8_step(p, end);
        if (allow_color_markers && cp == 0x02) {
            cur_colored = true;
            continue;
        }
        if (allow_color_markers && cp == 0x03) {
            cur_colored = false;
            continue;
        }
        if (cp == 0x200C || cp == 0x200D) {
            // Keep ZWNJ/ZWJ during shaping
        }
        if (is_arabic_cp(cp)) {
            has_arabic = true;
        }
        logical.push_back({cp, cur_colored, BidiType::ON, 0});
    }

    if (!has_arabic) {
        out.append(begin, end);
        return;
    }

    // 2. Arabic Contextual Shaping (with Lam-Alef ligatures)
    std::vector<CharItem> shaped;
    shaped.reserve(logical.size());

    auto find_prev_base = [&](size_t idx) -> int {
        for (int j = static_cast<int>(idx) - 1; j >= 0; --j) {
            if (!is_transparent_mark(logical[j].cp)) return j;
        }
        return -1;
    };
    auto find_next_base = [&](size_t idx) -> int {
        for (size_t j = idx + 1; j < logical.size(); ++j) {
            if (!is_transparent_mark(logical[j].cp)) return static_cast<int>(j);
        }
        return -1;
    };

    for (size_t i = 0; i < logical.size(); ++i) {
        uint32_t cp = logical[i].cp;
        if (is_transparent_mark(cp)) {
            // Skip tashkeel in ImGui (ImGui lacks GPOS mark attachment and renders marks with positive advance)
            continue;
        }
        if (cp == 0x200C || cp == 0x200D) {
            continue;
        }

        int prev_i = find_prev_base(i);
        int next_i = find_next_base(i);
        bool prev_j = (prev_i >= 0) && (logical[prev_i].cp == 0x200D || joins_left(logical[prev_i].cp));
        bool next_j = (next_i >= 0) && (logical[next_i].cp == 0x200D || joins_right(logical[next_i].cp));

        // Check Lam-Alef ligature
        if (cp == 0x0644 && next_i >= 0) {
            uint16_t lig = lam_alef_ligature(logical[next_i].cp, prev_j);
            if (lig != 0) {
                shaped.push_back({lig, logical[i].colored, BidiType::AL, 1});
                i = static_cast<size_t>(next_i);
                continue;
            }
        }

        const ArabicForms* forms = get_arabic_forms(cp);
        uint32_t out_cp = cp;
        if (forms) {
            if (prev_j && next_j && forms->medial) {
                out_cp = forms->medial;
            } else if (prev_j && forms->final_form) {
                out_cp = forms->final_form;
            } else if (next_j && forms->initial) {
                out_cp = forms->initial;
            } else {
                out_cp = forms->isolated;
            }
        }
        shaped.push_back({out_cp, logical[i].colored, classify_cp(out_cp), 0});
    }

    if (shaped.empty()) return;

    // 3. Determine paragraph base direction (UAX #9 P2/P3)
    uint8_t base_level = 1; // Default RTL if line has Arabic and no leading strong L
    for (const auto& item : shaped) {
        if (item.type == BidiType::L) {
            base_level = 0;
            break;
        }
        if (item.type == BidiType::AL || item.type == BidiType::R) {
            base_level = 1;
            break;
        }
    }

    // 4. Resolve weak types (W1-W7 subset tailored for technical UI strings, filenames, and units)
    BidiType last_strong = (base_level == 1) ? BidiType::AL : BidiType::L;
    for (size_t i = 0; i < shaped.size(); ++i) {
        BidiType t = shaped[i].type;
        if (t == BidiType::L || t == BidiType::R || t == BidiType::AL) {
            last_strong = t;
            if (t == BidiType::AL) shaped[i].type = BidiType::R;
        } else if (t == BidiType::EN) {
            // W7: EN following strong L (e.g. "PLA 1", "model.3mf", "v1.2") takes L so labels & paths stay contiguous.
            if (last_strong == BidiType::L) {
                shaped[i].type = BidiType::L;
                continue;
            }
            // Identifier/extension leading digits directly attached to Latin letters (e.g. ".3mf", "3D") act as L
            // when not inside pure decimal-before-unit patterns if preceded by '.' or at token start.
            size_t j = i;
            while (j < shaped.size() && shaped[j].type == BidiType::EN) ++j;
            bool followed_by_L = (j < shaped.size() && shaped[j].type == BidiType::L);
            bool preceded_by_dot_ext = (i > 0 && shaped[i - 1].cp == '.' &&
                (i == 1 || shaped[i - 2].type == BidiType::WS || shaped[i - 2].type == BidiType::ON));
            if (followed_by_L && preceded_by_dot_ext) {
                shaped[i - 1].type = BidiType::L;
                for (size_t k = i; k < j; ++k) shaped[k].type = BidiType::L;
                last_strong = BidiType::L;
                i = j - 1;
            }
        }
    }

    // Leading slash of Unix paths attached immediately to L/EN (e.g. /home/user, /dev/null) keeps path contiguous
    for (size_t i = 0; i + 1 < shaped.size(); ++i) {
        if (shaped[i].cp == '/' &&
            (i == 0 || shaped[i - 1].type == BidiType::WS || shaped[i - 1].type == BidiType::ON) &&
            (shaped[i + 1].type == BidiType::L || shaped[i + 1].type == BidiType::EN)) {
            shaped[i].type = BidiType::L;
        }
    }

    // ES / CS between EN/AN -> EN/AN (e.g. 0.20, 10:30, 1/4, 1-5), and unary +/- before EN (e.g. -5, +0.2)
    for (size_t i = 0; i < shaped.size(); ++i) {
        if (shaped[i].type == BidiType::CS || shaped[i].type == BidiType::ES) {
            bool resolved_pair = false;
            if (i > 0 && i + 1 < shaped.size()) {
                BidiType p_t = shaped[i - 1].type;
                BidiType n_t = shaped[i + 1].type;
                if (p_t == BidiType::EN && n_t == BidiType::EN) {
                    shaped[i].type = BidiType::EN;
                    resolved_pair = true;
                } else if (p_t == BidiType::AN && n_t == BidiType::AN && shaped[i].type == BidiType::CS) {
                    shaped[i].type = BidiType::AN;
                    resolved_pair = true;
                }
            }
            if (!resolved_pair && shaped[i].type == BidiType::ES && i + 1 < shaped.size() && shaped[i + 1].type == BidiType::EN) {
                bool at_token_start = (i == 0 || shaped[i - 1].type == BidiType::WS ||
                                       shaped[i - 1].type == BidiType::ON || shaped[i - 1].type == BidiType::CS);
                if (at_token_start) {
                    shaped[i].type = BidiType::EN;
                }
            }
        }
    }

    // ET adjacent to EN -> EN (e.g. 100%, +5, $10)
    for (size_t i = 0; i < shaped.size(); ++i) {
        if (shaped[i].type == BidiType::ET) {
            bool adj_en = (i > 0 && shaped[i - 1].type == BidiType::EN) ||
                          (i + 1 < shaped.size() && shaped[i + 1].type == BidiType::EN);
            if (adj_en) shaped[i].type = BidiType::EN;
        }
    }

    // 5. Resolve neutrals (N1-N2)
    auto strong_for_neutral = [&](BidiType t) -> int {
        if (t == BidiType::L) return 0;
        if (t == BidiType::R || t == BidiType::AN) return 1;
        if (t == BidiType::EN) return 1; // For N1/N2 against R: EN acts like R in UAX#9 N1!
        return -1;
    };

    for (size_t i = 0; i < shaped.size(); ++i) {
        if (strong_for_neutral(shaped[i].type) != -1) continue;
        size_t j = i;
        while (j < shaped.size() && strong_for_neutral(shaped[j].type) == -1) ++j;

        BidiType left_t = (i > 0) ? shaped[i - 1].type : (base_level ? BidiType::R : BidiType::L);
        BidiType right_t = (j < shaped.size()) ? shaped[j].type : (base_level ? BidiType::R : BidiType::L);

        // Treat EN/AN as R for surrounding neutral resolution
        auto norm_n = [](BidiType t) {
            return (t == BidiType::L) ? BidiType::L : BidiType::R;
        };
        BidiType resolved = (norm_n(left_t) == norm_n(right_t)) ? norm_n(left_t) : (base_level ? BidiType::R : BidiType::L);
        for (size_t k = i; k < j; ++k) {
            shaped[k].type = resolved;
        }
        i = j - 1;
    }

    // 6. Resolve implicit levels (I1-I2)
    uint8_t max_level = base_level;
    for (auto& item : shaped) {
        if ((base_level & 1) == 0) {
            if (item.type == BidiType::R) item.level = base_level + 1;
            else if (item.type == BidiType::AN || item.type == BidiType::EN) item.level = base_level + 2;
            else item.level = base_level;
        } else {
            if (item.type == BidiType::L || item.type == BidiType::EN || item.type == BidiType::AN)
                item.level = base_level + 1;
            else
                item.level = base_level;
        }
        if (item.level > max_level) max_level = item.level;
        if (item.level & 1) {
            item.cp = mirror_bracket(item.cp);
        }
    }

    // 7. Reorder by embedding level (L2)
    for (uint8_t lvl = max_level; lvl >= 1; --lvl) {
        size_t i = 0;
        while (i < shaped.size()) {
            if (shaped[i].level >= lvl) {
                size_t j = i + 1;
                while (j < shaped.size() && shaped[j].level >= lvl) ++j;
                std::reverse(shaped.begin() + i, shaped.begin() + j);
                i = j;
            } else {
                ++i;
            }
        }
    }

    // 8. Emit UTF-8 with color markers preserved
    bool emitted_colored = false;
    for (const auto& item : shaped) {
        if (allow_color_markers && item.colored != emitted_colored) {
            out.push_back(item.colored ? '\x02' : '\x03');
            emitted_colored = item.colored;
        }
        append_utf8(out, item.cp);
    }
    if (allow_color_markers && emitted_colored) {
        out.push_back('\x03');
    }
}

} // namespace

bool contains_arabic_utf8(const char* begin, const char* end) {
    if (!begin) return false;
    if (!end) {
        for (const char* p = begin; *p; ++p) {
            uint8_t b = static_cast<uint8_t>(*p);
            if (b >= 0xD8 && b <= 0xDB) return true;
        }
        return false;
    }
    for (const char* p = begin; p < end; ++p) {
        uint8_t b = static_cast<uint8_t>(*p);
        if (b >= 0xD8 && b <= 0xDB) return true;
    }
    return false;
}

std::string shape_and_reorder_text(const char* begin, const char* end, bool allow_color_markers) {
    if (!begin) return {};
    if (!end) {
        end = begin + std::char_traits<char>::length(begin);
    }
    std::string out;
    out.reserve(static_cast<size_t>(end - begin) + 32);

    const char* p = begin;
    if (allow_color_markers && p < end && *p == '\x01') {
        out.push_back('\x01');
        ++p;
        allow_color_markers = false;
    }

    while (p < end) {
        const char* nl = p;
        while (nl < end && *nl != '\n') ++nl;
        const char* line_end = nl;
        bool has_cr = (line_end > p && *(line_end - 1) == '\r');
        if (has_cr) --line_end;

        process_line(p, line_end, allow_color_markers, out);
        if (has_cr) out.push_back('\r');
        if (nl < end && *nl == '\n') {
            out.push_back('\n');
            p = nl + 1;
        } else {
            break;
        }
    }
    return out;
}

std::string shape_and_reorder_for_imgui(const char* begin, const char* end) {
    return shape_and_reorder_text(begin, end, true);
}

} // namespace bambu_ar
