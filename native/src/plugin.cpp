#include <vise.h>
#include "profile.hpp"
#include <bit>
#include <cmath>
#include <initializer_list>
#include <utility>

namespace {
using namespace vcser;
const vise_host_api_v1* host=nullptr;
vise_handle_t tick{}, hello_sub{}, profile_sub{},cancel_sub{};
Session session;
constexpr uint64_t EXISTS=0xD1F0E9882BD42914ULL, IS_PED=0xD225B15A307E896EULL,
 IS_PLAYER=0x73934974EDACB3CBULL, MODEL=0x6DEF2C9A2589560CULL,
 HEALTH=0x158C3F087DC97878ULL, MAX_HP=0x17CDB10CB8FF5BE9ULL,
 SET_MAX=0xB0CBE62C0A09C873ULL, SET_HP=0x742054EA53D89812ULL,
 DEAD=0x7736AFC7CCE82124ULL, PLAYER=0x6471F11FF69D8A77ULL,
 PARTNER=0xDA47D31E9BE29968ULL,
 MAX_ARMOR=0x9B2B5774602469A3ULL, ARMOR=0x8A0D044446E8FB87ULL,
 SET_ARMOR=0xD4074D363491668FULL,
 SET_COMBAT_ATTR=0xF86A1FE660886B8CULL, SET_ABILITY=0xC94D0257389DD3F2ULL,
 SET_ACCURACY=0xE2B62149851047A3ULL, GET_ACCURACY=0x1343F329C80B52A9ULL,
 SET_CONFIG=0x40BE3B9CE6EC01B3ULL, GET_CONFIG=0x376D4AEC811ACEE7ULL;

vise_str_view_t view(std::string_view s){return {s.data(),s.size()};}
std::string_view str(vise_str_view_t s){return s.data?std::string_view(s.data,s.len):std::string_view{};}
void log(vise_log_level_t level,std::string_view s){if(host&&host->log)host->log(host->ctx,level,view(s));}
bool capability(std::string_view s){int32_t yes=0;return host&&host->query_capability(host->ctx,view(s),&yes)==VISE_OK&&yes!=0;}
std::optional<vise_native_ctx_v1> invoke(uint64_t hash,std::initializer_list<uint64_t> args){
    if(!host||args.size()>VISE_NATIVE_MAX_ARGS)return {};
    vise_native_ctx_v1 c{};c.size=sizeof(c);c.arg_count=static_cast<uint32_t>(args.size());
    std::copy(args.begin(),args.end(),c.args);
    if(host->invoke_native(host->ctx,hash,&c)!=VISE_OK)return {};
    return c;
}
std::optional<uint64_t> scalar(uint64_t h,std::initializer_list<uint64_t> args){
    auto c=invoke(h,args);if(!c||c->return_count<1)return {};return c->returns[0];
}
std::optional<bool> boolean(uint64_t h,std::initializer_list<uint64_t> args){
    auto v=scalar(h,args);if(!v)return {};return uint32_t(*v)!=0;
}
std::optional<int> integer(uint64_t h,std::initializer_list<uint64_t> args){
    auto v=scalar(h,args);if(!v)return {};return int32_t(uint32_t(*v));
}
std::optional<float> real(uint64_t h,std::initializer_list<uint64_t> args){
    auto v=scalar(h,args);if(!v)return {};
    float f=std::bit_cast<float>(uint32_t(*v));
    if(!std::isfinite(f)||f<0||f>10000)return {};
    return f;
}
bool actor_valid(const Request& r){
    const auto a=r.actor;
    if(boolean(EXISTS,{a.lo,a.hi})!=true||boolean(IS_PED,{a.lo,a.hi})!=true||
       boolean(IS_PLAYER,{a.lo,a.hi})!=false||boolean(DEAD,{a.lo,a.hi,1})!=false||
       scalar(MODEL,{a.lo,a.hi})!=r.model)return false;
    auto p=invoke(PLAYER,{});
    if(!p||p->return_count<2||(p->returns[0]==a.lo&&p->returns[1]==a.hi))return false;
    auto partner=invoke(PARTNER,{});
    // Exclude the current story partner when the engine returns its handle.
    return !partner||partner->return_count<2||partner->returns[0]!=a.lo||partner->returns[1]!=a.hi;
}
// Public native ABI from the pinned SDK research; no memory writes or model
// swaps. Let the engine choose cover and combat animations. Never enable
// perfect accuracy, infinite clips, or invulnerability.
bool configure_combat(const Request& r){
    if(!actor_valid(r))return false;
    const auto a=r.actor;
    const auto p=combat_profile(r.package);
    if(!invoke(SET_CONFIG,{a.lo,a.hi,33,0})||boolean(GET_CONFIG,{a.lo,a.hi,33})!=false)return false;
    constexpr std::array<std::pair<uint32_t,bool>,7> attrs{{
        {6,true},   // AlwaysEquipBestWeapon
        {7,true},   // AlwaysFight (scripted injury withdrawal still takes precedence)
        {8,false},  // AlwaysFlee
        {16,false}, // CanCharge
        {43,true},  // DisableFleeFromCombat
        {79,false}, // PerfectAccuracy
        {102,true}  // UseCover
    }};
    for(auto [id,on]:attrs)if(!invoke(SET_COMBAT_ATTR,{a.lo,a.hi,id,on?1ULL:0ULL}))return false;
    if(!invoke(SET_ABILITY,{a.lo,a.hi,uint32_t(p.ability)})||
       !invoke(SET_ACCURACY,{a.lo,a.hi,uint32_t(p.accuracy)}))return false;
    auto accuracy=integer(GET_ACCURACY,{a.lo,a.hi});
    // Native float-to-int conversion can truncate by one. Other combat
    // attribute/ability setters lack a verified getter in this SDK.
    return accuracy&&*accuracy>=0&&*accuracy<=100&&std::abs(*accuracy-p.accuracy)<=1&&actor_valid(r);
}
struct Result{std::string_view status;int max{},hp{};bool armor{};};
Result apply(const Request& r){
    if(!capability("natives"))return {"unsupported"};
    if(!actor_valid(r))return {"refused"};
    const auto a=r.actor;
    auto max=integer(MAX_HP,{a.lo,a.hi}),hp=integer(HEALTH,{a.lo,a.hi});
    if(!max||!hp||*max!=r.max||*hp!=r.hp)return {"refused"};
    std::array<float,6> caps{},armor{};
    bool armor_readable=true;float capacity=0;
    for(unsigned i=0;i<6;++i){
        auto c=real(MAX_ARMOR,{a.lo,a.hi,i}),v=real(ARMOR,{a.lo,a.hi,i});
        if(!c||!v){armor_readable=false;break;}
        caps[i]=*c;armor[i]=*v;capacity+=*c;
    }
    if(premium(r.package)&&(!armor_readable||capacity<=0))return {"refused"};
    const int wanted=target_max(*max,r.package),new_hp=target_health(*hp,*max,wanted);
    if(!wanted||!new_hp)return {"refused"};
    if(wanted!=*max){
        // Seven cells for the health setter; no pointers or guessed task tokens.
        if(!invoke(SET_MAX,{a.lo,a.hi,uint32_t(wanted)}))return {"uncertain"};
        if(integer(MAX_HP,{a.lo,a.hi})!=wanted)return {"uncertain"};
        auto current=integer(HEALTH,{a.lo,a.hi});
        if(!current||*current<=0)return {"uncertain"};
        if(*current!=new_hp&&!invoke(SET_HP,{a.lo,a.hi,uint32_t(new_hp),0,0,0,0}))return {"uncertain"};
    }
    bool armor_ok=false;
    if(armor_readable&&capacity>0){
        const auto fraction=armor_fraction(r.package);
        for(unsigned i=0;i<6;++i){
            const auto v=caps[i]*fraction;
            if(v>armor[i]&&!invoke(SET_ARMOR,{a.lo,a.hi,std::bit_cast<uint32_t>(v),i,0}))return {"uncertain"};
        }
        float total=0;
        for(unsigned i=0;i<6;++i){
            auto v=real(ARMOR,{a.lo,a.hi,i});if(!v)return {"uncertain"};
            total+=std::min(*v,caps[i]);
        }
        armor_ok=total>=capacity*(premium(r.package)?0.8f:fraction*0.9f);
    }
    auto actual=integer(MAX_HP,{a.lo,a.hi}),current=integer(HEALTH,{a.lo,a.hi});
    if(!actual||!current||*actual!=wanted||*current!=new_hp||!actor_valid(r)||(premium(r.package)&&!armor_ok))
        return {"uncertain",actual.value_or(0),current.value_or(0),armor_ok};
    if(!configure_combat(r))return {"uncertain",*actual,*current,armor_ok};
    return {"ok",*actual,*current,armor_ok};
}
void emit(std::string_view name,std::string payload){
    payload.insert(payload.begin(),'"');payload.push_back('"');
    host->emit_event(host->ctx,view(name),view(payload),VISE_EVENT_EMIT_DEFERRED);
}
void reply(const Request& r,Result result){
    emit("vcser:profile_reply","2|"+r.nonce+"|"+std::to_string(r.id)+"|"+std::string(result.status)+"|"+
        std::to_string(result.max)+"|"+std::to_string(result.hp)+"|"+(result.armor?"1":"0"));
}
void VISE_CALL on_event(void*,vise_str_view_t name,vise_str_view_t payload){
    try{
        if(str(name)=="vcser:hello"){
            auto n=parse_hello(str(payload));if(n&&session.hello(*n))
                emit("vcser:hello_reply","2|"+*n+"|"+(capability("natives")?"ok":"unavailable"));
        }else if(str(name)=="vcser:cancel"){
            auto f=fields<3>(str(payload));unsigned id=0;
            if(f&&(*f)[0]=="2"&&number((*f)[2],id))session.cancel((*f)[1],id);
        }else if(str(name)=="vcser:profile"){
            auto r=parse_profile(str(payload));
            // Duplicate/stale or saturated requests are ignored: a timeout is
            // uncertain, never an invitation to apply the multiplier twice.
            if(r) (void)session.admit(*r);
        }
    }catch(...){log(VISE_LOG_ERROR,"Vice Services native event rejected");}
}
void VISE_CALL on_tick(void*,double){
    try{if(auto r=session.pop()){auto result=apply(*r);reply(*r,result);if(result.status!="ok")log(VISE_LOG_WARN,"Vice Services native profile not confirmed");}}
    catch(...){log(VISE_LOG_ERROR,"Vice Services native profile exception");}
}
}
VISE_PLUGIN_ENTRY(const vise_host_api_v1* api,vise_plugin_info_v1* info){
    if(!vise_host_compatible(api))return VISE_ERR_ABI_MISMATCH;
    if(host)return VISE_ERR_ALREADY_REGISTERED;
    if(!info||!api->register_tick||!api->unregister_tick||!api->subscribe_event||!api->unsubscribe_event||
        !api->emit_event||!api->query_capability||!api->invoke_native)return VISE_ERR_NOT_SUPPORTED;
    host=api;
    auto s=api->subscribe_event(api->ctx,view("vcser:hello"),on_event,nullptr,&hello_sub);
    if(s!=VISE_OK){host=nullptr;return s;}
    s=api->subscribe_event(api->ctx,view("vcser:profile"),on_event,nullptr,&profile_sub);
    if(s!=VISE_OK){api->unsubscribe_event(api->ctx,hello_sub);host=nullptr;return s;}
    s=api->subscribe_event(api->ctx,view("vcser:cancel"),on_event,nullptr,&cancel_sub);
    if(s!=VISE_OK){api->unsubscribe_event(api->ctx,profile_sub);api->unsubscribe_event(api->ctx,hello_sub);host=nullptr;return s;}
    s=api->register_tick(api->ctx,on_tick,nullptr,&tick);
    if(s!=VISE_OK){api->unsubscribe_event(api->ctx,cancel_sub);api->unsubscribe_event(api->ctx,profile_sub);api->unsubscribe_event(api->ctx,hello_sub);host=nullptr;return s;}
    *info={sizeof(*info),VISE_ABI_MAJOR,VISE_ABI_MINOR,view("Vice Services"),view("1.0.4"),view("Vice Services")};
    log(VISE_LOG_INFO,"Vice Services ASI initialized");
    return VISE_OK;
}
VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1* api){
    if(!host||api!=host)return;
    api->unregister_tick(api->ctx,tick);
    api->unsubscribe_event(api->ctx,cancel_sub);
    api->unsubscribe_event(api->ctx,profile_sub);
    api->unsubscribe_event(api->ctx,hello_sub);
    session=Session{};
    log(VISE_LOG_INFO,"Vice Services ASI shutdown");
    host=nullptr;
}
