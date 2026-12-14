#include "profile.hpp"
#include <iostream>
#include <cstdlib>
using namespace vcser;
#define CHECK(x) do { if (!(x)) { std::cerr << "FAIL line " << __LINE__ << ": " #x "\n"; return 1; } } while(false)
int main() {
    CHECK(target_max(200, Package::standard)==240);
    CHECK(target_max(200, Package::professional)==300);
    CHECK(target_max(200, Package::tactical)==350);
    CHECK(target_max(200, Package::backup)==270);
    CHECK(target_max(390, Package::tactical)==400);
    CHECK(target_max(500, Package::standard)==500);
    CHECK(target_max(0, Package::standard)==0);
    CHECK(combat_profile(Package::standard).ability==1 && combat_profile(Package::standard).accuracy==55);
    CHECK(combat_profile(Package::professional).ability==2 && combat_profile(Package::professional).accuracy==72);
    CHECK(combat_profile(Package::tactical).accuracy==82 && combat_profile(Package::backup).accuracy==65);
    CHECK(target_health(100,200,300)==150);
    CHECK(target_health(1,200,240)==1);
    auto r=parse_profile("\"2|1234abcd|7|0102030405060708090a0b0c0d0e0f10|1234567890abcdef|200|100|professional\"");
    CHECK(r && r->id==7 && r->actor.lo==0x0807060504030201ULL && r->actor.hi==0x100f0e0d0c0b0a09ULL);
    CHECK(r->model==0x1234567890abcdefULL && r->max==200 && r->hp==100 && r->package==Package::professional);
    CHECK(!parse_profile("\"2|1234abcd|7|00000000000000000000000000000000|1234567890abcdef|200|100|standard\""));
    CHECK(!parse_profile("\"2|1234abcd|7|ffffffff05060708090a0b0c0d0e0f10|1234567890abcdef|200|100|standard\""));
    CHECK(!parse_profile("\"2|1234abcd|7|0102030405060708090a0b0c0d0e0f10|1234567890abcdef|200|201|standard\""));
    CHECK(!parse_profile("\"2|1234abcd|7|0102030405060708090a0b0c0d0e0f10|1234567890abcdef|200|100|unknown\""));
    CHECK(!parse_profile(std::string(400,'x')));
    CHECK(parse_hello("\"2|1234abcd\"")=="1234abcd");
    CHECK(!parse_hello("\"1|1234abcd\""));
    CHECK(!parse_hello("\"1|12|34\""));
    CHECK(!parse_hello("\"1|bad\\n\""));
    Session session;
    CHECK(session.hello("1234abcd"));
    CHECK(session.admit(*r));
    CHECK(!session.admit(*r));
    CHECK(session.pending()==1);
    CHECK(session.pop()->id==7 && session.pending()==0);
    CHECK(!session.admit(*r));
    CHECK(session.hello("1234abcd") && !session.admit(*r));
    CHECK(session.hello("ffffeeee"));
    CHECK(!session.admit(*r));
    r->nonce="ffffeeee";
    for(unsigned i=1;i<=8;++i){r->id=i;CHECK(session.admit(*r));}
    r->id=9;CHECK(!session.admit(*r));
    CHECK(session.pending()==8);
    CHECK(session.pop()->id==1);
    CHECK(session.admit(*r));
    std::cout << "Native protocol and profile tests OK\n";
}
