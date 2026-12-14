// Exercise the real plugin native adapter through a checked mock host.
#include "../src/plugin.cpp"
#include <iostream>

#define CHECK(x) do { if(!(x)){std::cerr<<"FAIL line "<<__LINE__<<": " #x "\n";return 1;} } while(false)
namespace {
int maximum=200,health=100,writes=0;
bool player=false,partner_actor=false,dead=false,available=true,reject=false,reject_combat=false,bad_accuracy=false,friendly=true;
int accuracy=0,ability=0,combat_writes=0;
std::array<bool,163> attrs{};
float capacity=100,armor=0;
constexpr uint64_t lo=0x0807060504030201ULL,hi=0x100f0e0d0c0b0a09ULL,model=0x1234567890abcdefULL;
vise_status_t VISE_CALL query(void*,vise_str_view_t,int32_t* yes){*yes=available?1:0;return VISE_OK;}
vise_status_t VISE_CALL native(void*,uint64_t hash,vise_native_ctx_v1* c){
    c->return_count=1;
    auto ret=[&](uint64_t x){c->returns[0]=x;return VISE_OK;};
    if(hash==PLAYER){if(c->arg_count!=0)return VISE_ERR_INVALID_ARG;c->return_count=2;c->returns[0]=9;c->returns[1]=8;return VISE_OK;}
    if(hash==PARTNER){if(c->arg_count!=0)return VISE_ERR_INVALID_ARG;c->return_count=2;c->returns[0]=partner_actor?lo:0;c->returns[1]=partner_actor?hi:0;return VISE_OK;}
    if(c->arg_count<2||c->args[0]!=lo||c->args[1]!=hi)return VISE_ERR_INVALID_ARG;
    switch(hash){
    case EXISTS:case IS_PED:return ret(1);
    case IS_PLAYER:return ret(player?1:0);
    case DEAD:if(c->arg_count!=3)return VISE_ERR_INVALID_ARG;return ret(dead?1:0);
    case MODEL:return ret(model);
    case HEALTH:return ret(health);
    case MAX_HP:return ret(maximum);
    case MAX_ARMOR:if(c->arg_count!=3||c->args[2]>5)return VISE_ERR_INVALID_ARG;return ret(std::bit_cast<uint32_t>(c->args[2]==1?capacity:0.0f));
    case ARMOR:if(c->arg_count!=3||c->args[2]>5)return VISE_ERR_INVALID_ARG;return ret(std::bit_cast<uint32_t>(c->args[2]==1?armor:0.0f));
    case SET_MAX:
        ++writes;
        if(c->arg_count!=3||reject)return VISE_ERR_INTERNAL;
        maximum=int(c->args[2]);return VISE_OK;
    case SET_HP:
        ++writes;
        if(c->arg_count!=7||c->args[3]||c->args[4]||c->args[5]||c->args[6])return VISE_ERR_INVALID_ARG;
        health=int(c->args[2]);return VISE_OK;
    case SET_ARMOR:
        ++writes;
        if(c->arg_count!=5||c->args[3]!=1||c->args[4]!=0)return VISE_ERR_INVALID_ARG;
        armor=std::bit_cast<float>(uint32_t(c->args[2]));return VISE_OK;
    case SET_CONFIG:
        if(c->arg_count!=4||c->args[2]!=33||c->args[3]!=0)return VISE_ERR_INVALID_ARG;
        friendly=false;++combat_writes;return VISE_OK;
    case GET_CONFIG:
        if(c->arg_count!=3||c->args[2]!=33)return VISE_ERR_INVALID_ARG;
        return ret(friendly?1:0);
    case SET_COMBAT_ATTR:
        if(c->arg_count!=4||c->args[2]>=attrs.size()||c->args[3]>1||reject_combat)return VISE_ERR_INVALID_ARG;
        attrs[c->args[2]]=c->args[3]!=0;++combat_writes;return VISE_OK;
    case SET_ABILITY:
        if(c->arg_count!=3||c->args[2]>3)return VISE_ERR_INVALID_ARG;
        ability=int(c->args[2]);++combat_writes;return VISE_OK;
    case SET_ACCURACY:
        if(c->arg_count!=3||c->args[2]>100)return VISE_ERR_INVALID_ARG;
        accuracy=int(c->args[2]);++combat_writes;return VISE_OK;
    case GET_ACCURACY:
        if(c->arg_count!=2)return VISE_ERR_INVALID_ARG;
        return ret(bad_accuracy?0:accuracy);
    default:return VISE_ERR_NOT_FOUND;
    }
}
}
int main(){
    vise_host_api_v1 api{};
    api.query_capability=query;api.invoke_native=native;host=&api;
    vcser::Request request{"1234abcd",1,{lo,hi},model,200,100,vcser::Package::professional};
    auto r=apply(request);
    CHECK(r.status=="ok" && r.max==300 && r.hp==150 && r.armor);
    CHECK(maximum==300 && health==150 && armor>=89.9f && writes==3);
    CHECK(ability==2 && accuracy==72 && !friendly && attrs[6] && attrs[7] && !attrs[8] && !attrs[16] && attrs[43] && !attrs[79] && attrs[102] && !attrs[107]);
    CHECK(combat_writes==10);
    CHECK(apply(request).status=="refused" && writes==3);
    maximum=200;health=100;armor=0;writes=0;
    player=true;CHECK(apply(request).status=="refused" && writes==0);player=false;
    dead=true;CHECK(apply(request).status=="refused" && writes==0);dead=false;
    partner_actor=true;CHECK(apply(request).status=="refused" && writes==0);partner_actor=false;
    capacity=0;CHECK(apply(request).status=="refused" && writes==0);capacity=100;
    available=false;CHECK(apply(request).status=="unsupported" && writes==0);available=true;
    reject=true;CHECK(apply(request).status=="uncertain" && writes==1);reject=false;
    maximum=200;health=100;armor=0;reject_combat=true;
    CHECK(apply(request).status=="uncertain");reject_combat=false;
    maximum=200;health=100;armor=0;bad_accuracy=true;
    CHECK(apply(request).status=="uncertain");bad_accuracy=false;
    host=nullptr;
    vcser::Session s;CHECK(s.hello("1234abcd")&&s.admit(request));
    s.cancel(request.nonce,request.id);
    CHECK(s.pending()==0 && !s.admit(request));
    std::cout<<"Native adapter read-back and cancellation tests OK\n";
}
