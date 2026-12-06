#pragma once
#include <cstddef>

namespace bambu_ar {
struct HookRequest { void* target; void* detour; void** original; };
enum class HookGroupResult { installed, declined, rollback_failed };

// Hooks are created disabled. A failed group must leave no callable half-group.
template <typename Create, typename Remove>
HookGroupResult create_hook_group(const HookRequest* requests, std::size_t count, Create create, Remove remove) {
    for (std::size_t i = 0; i < count; ++i) {
        if (!requests[i].target || !requests[i].detour || !requests[i].original)
            return HookGroupResult::declined;
    }
    std::size_t made = 0;
    for (; made < count; ++made) {
        if (!create(requests[made])) break;
    }
    if (made == count) return HookGroupResult::installed;
    bool rolled_back = true;
    while (made) {
        const auto& request = requests[--made];
        if (remove(request.target)) *request.original = nullptr;
        else rolled_back = false;
    }
    return rolled_back ? HookGroupResult::declined : HookGroupResult::rollback_failed;
}
}
