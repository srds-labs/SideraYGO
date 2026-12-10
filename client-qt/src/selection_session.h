#pragma once

#include <algorithm>
#include <optional>
#include <unordered_set>
#include <vector>

namespace sidera {

// 使用卡片实例标识，避免把两张同名卡合并。结果保持候选顺序，供协议适配使用。
class SelectionSession {
public:
    bool begin(std::vector<int> candidates, int minimum, int maximum) {
        clear();
        const std::unordered_set<int> unique(candidates.begin(), candidates.end());
        if(minimum < 0 || maximum < minimum || maximum > static_cast<int>(candidates.size())
           || unique.size() != candidates.size())
            return false;
        candidates_ = std::move(candidates);
        minimum_ = minimum;
        maximum_ = maximum;
        active_ = true;
        return true;
    }
    bool toggle(int instance) {
        if(!active_ || std::find(candidates_.begin(), candidates_.end(), instance) == candidates_.end())
            return false;
        if(selected_.erase(instance))
            return true;
        if(static_cast<int>(selected_.size()) >= maximum_)
            return false;
        selected_.insert(instance);
        return true;
    }
    bool active() const { return active_; }
    bool selected(int instance) const { return selected_.count(instance) != 0; }
    int count() const { return static_cast<int>(selected_.size()); }
    bool canConfirm() const { return active_ && count() >= minimum_ && count() <= maximum_; }
    std::optional<std::vector<int>> confirm() {
        if(!canConfirm())
            return std::nullopt;
        std::vector<int> result;
        for(int instance : candidates_)
            if(selected(instance))
                result.push_back(instance);
        clear();
        return result;
    }
    void clear() {
        candidates_.clear();
        selected_.clear();
        active_ = false;
        minimum_ = maximum_ = 0;
    }
private:
    std::vector<int> candidates_;
    std::unordered_set<int> selected_;
    int minimum_ = 0;
    int maximum_ = 0;
    bool active_ = false;
};

}
