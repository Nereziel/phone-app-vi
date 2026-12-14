#pragma once
#include <algorithm>
#include <array>
#include <charconv>
#include <cstdint>
#include <deque>
#include <optional>
#include <string>
#include <string_view>

namespace vcser {
enum class Package {standard,professional,tactical,backup};
struct Actor { uint64_t lo{},hi{}; };
struct Request { std::string nonce; unsigned id{}; Actor actor; uint64_t model{}; int max{},hp{}; Package package{}; };

inline bool is_hex(std::string_view s) {
    return !s.empty() && std::all_of(s.begin(),s.end(),[](char c){return (c>='0'&&c<='9')||(c>='a'&&c<='f')||(c>='A'&&c<='F');});
}
inline bool valid_nonce(std::string_view s){return s.size()>=8 && s.size()<=32 && is_hex(s);}
template<class T> inline bool number(std::string_view s,T& value,int base=10) {
    if(s.empty()) return false;
    auto r=std::from_chars(s.data(),s.data()+s.size(),value,base);
    return r.ec==std::errc{} && r.ptr==s.data()+s.size();
}
template<size_t N> inline std::optional<std::array<std::string_view,N>> fields(std::string_view s) {
    // Payload is one JSON string containing only unescaped protocol characters.
    if(s.size()<2 || s.size()>256 || s.front()!='"' || s.back()!='"') return {};
    s.remove_prefix(1);s.remove_suffix(1);
    for(char c:s) if(c<32 || c>126 || c=='"' || c=='\\') return {};
    std::array<std::string_view,N> a{};
    for(size_t i=0;i<N;++i){
        auto pos=s.find('|');
        if(i+1==N){if(pos!=s.npos || s.empty()) return {};a[i]=s;}
        else{if(pos==s.npos || pos==0) return {};a[i]=s.substr(0,pos);s.remove_prefix(pos+1);}
    }
    return a;
}
inline std::optional<std::string> parse_hello(std::string_view s){
    auto f=fields<2>(s);if(!f||(*f)[0]!="2"||!valid_nonce((*f)[1])) return {};
    return std::string((*f)[1]);
}
inline std::optional<Request> parse_profile(std::string_view s){
    auto f=fields<8>(s);
    if(!f || (*f)[0]!="2" || !valid_nonce((*f)[1])) return {};
    Request r; r.nonce=(*f)[1];
    if(!number((*f)[2],r.id)||!r.id||r.id>1000000000U) return {};
    auto h=(*f)[3], m=(*f)[4];
    if(h.size()!=32||!is_hex(h)||m.size()!=16||!is_hex(m)||!number(m,r.model,16)||!r.model) return {};
    for(unsigned i=0;i<16;++i){
        unsigned b{};if(!number(h.substr(i*2,2),b,16)) return {};
        if(i<8) r.actor.lo|=uint64_t(b)<<(i*8);
        else r.actor.hi|=uint64_t(b)<<((i-8)*8);
    }
    if(!(r.actor.lo||r.actor.hi)) return {};
    for(auto q:{r.actor.lo,r.actor.hi}) if(uint32_t(q)==0xffffffffU||uint32_t(q>>32)==0xffffffffU) return {};
    if(!number((*f)[5],r.max)||!number((*f)[6],r.hp)||r.max<=0||r.max>10000||r.hp<=0||r.hp>r.max) return {};
    auto p=(*f)[7];
    if(p=="standard")r.package=Package::standard;
    else if(p=="professional")r.package=Package::professional;
    else if(p=="tactical")r.package=Package::tactical;
    else if(p=="backup")r.package=Package::backup;
    else return {};
    return r;
}
inline int target_max(int base,Package p){
    if(base<=0||base>10000)return 0;
    const int percent=p==Package::standard?120:p==Package::professional?150:p==Package::tactical?175:135;
    return std::max(base,std::min(400,(base*percent+50)/100));
}
inline int target_health(int hp,int old_max,int new_max){
    if(old_max<=0||hp<=0||hp>old_max||new_max<old_max||new_max>10000)return 0;
    return std::clamp(int((int64_t(hp)*new_max+old_max/2)/old_max),1,new_max);
}
inline bool premium(Package p){return p==Package::professional||p==Package::tactical;}
inline float armor_fraction(Package p){return premium(p)?0.9f:p==Package::backup?0.6f:0.5f;}
struct CombatProfile {int ability,accuracy;};
inline constexpr CombatProfile combat_profile(Package p){
    switch(p){
        case Package::standard:return {1,55};
        case Package::professional:return {2,72};
        case Package::tactical:return {2,82};
        case Package::backup:return {2,65};
    }
    return {1,55};
}
class Session {
    std::string nonce_;
    unsigned last_{};
    std::deque<Request> queue_;
    std::deque<std::string> retired_;
public:
    bool hello(std::string_view n){
        if(!valid_nonce(n))return false;
        if(n==nonce_)return true;
        if(std::find(retired_.begin(),retired_.end(),n)!=retired_.end())return false;
        if(!nonce_.empty()){retired_.push_back(nonce_);if(retired_.size()>16)retired_.pop_front();}
        nonce_=n;last_=0;queue_.clear();return true;
    }
    bool admit(const Request& r){
        if(r.nonce!=nonce_||r.id<=last_||queue_.size()>=8)return false;
        queue_.push_back(r);last_=r.id;return true;
    }
    void cancel(std::string_view nonce,unsigned id){
        if(nonce!=nonce_||id==0||id>1000000000U)return;
        last_=std::max(last_,id);
        std::erase_if(queue_,[&](const Request& r){return r.id==id;});
    }
    size_t pending()const{return queue_.size();}
    std::optional<Request> pop(){
        if(queue_.empty())return {};
        auto r=std::move(queue_.front());queue_.pop_front();return r;
    }
};
}
