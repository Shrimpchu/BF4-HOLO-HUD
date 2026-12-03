/* Synthetic-memory tests of the exact shipped bridge implementation, no game required. */
#include <stdlib.h>
#include <assert.h>
#include "../native/bf4hud_bridge.c"
static void* blocks[32];static size_t lengths[32];static int block_count;
static uintptr_t cells[8];static uintptr_t pm,local_user,em,gm,hm,wm,im;
static uint32_t capacity=35,settings_calls;static int swapped;
static const char* target_build="25480438";
static void* alloc(size_t size){void* p=calloc(1,size);assert(p);blocks[block_count]=p;lengths[block_count++]=size;return p;}
static void put32(uintptr_t at,uint32_t value){memcpy((void*)at,&value,4);}
static void put64(uintptr_t at,uint64_t value){memcpy((void*)at,&value,8);}
static int fake_read(uintptr_t at,void* out,size_t n){
    for(int i=0;i<block_count;i++){
        uintptr_t base=(uintptr_t)blocks[i];
        if(at>=base&&at-base<=lengths[i]&&n<=lengths[i]-(at-base)){memcpy(out,(void*)at,n);return 0;}
    }
    if(at>=(uintptr_t)cells&&at+n<=(uintptr_t)cells+sizeof cells){memcpy(out,(void*)at,n);return 0;}
    return 1;
}
static uintptr_t fake_global(HfMod* mod,const char* name){
    (void)mod;
    const char* names[]={"PlayerManager","LocalUser","EntityManager","GameMode","HealthManager","WielderManager","InventoryManager"};
    for(int i=0;i<7;i++)if(!strcmp(names[i],name))return(uintptr_t)&cells[i];return 0;
}
static int fake_live(HfMod* mod,HfRef resource,const HfField* f,HfLiveValue* out){
    (void)mod;(void)resource;settings_calls++;memset(out,0,sizeof *out);
    if(!strcmp(f->component,"WeaponMagazineComponentData")){out->now.type=f->type;out->now.number=capacity;return 2;}return 0;
}
static const char* fake_build(void){return target_build;}
static void map(uintptr_t at,uint32_t key,uint32_t value){
    uint32_t* rows=(uint32_t*)alloc(8*8);for(int i=0;i<16;i++)rows[i]=0xffffffffu;
    rows[(key%8)*2]=key;rows[(key%8)*2+1]=value;
    put64(at,(uintptr_t)rows);put32(at+8,8);put32(at+12,0xffffffffu);put32(at+16,1);
}
static void two_map(uintptr_t at,uint32_t k0,uint32_t v0,uint32_t k1,uint32_t v1){
    map(at,k0,v0);uint32_t* rows=*(uint32_t**)at;
    rows[(k1%8)*2]=k1;rows[(k1%8)*2+1]=v1;
}
#define CHECK(c) do{checks++;if(!(c)){fprintf(stderr,"FAIL line %d: %s\n",__LINE__,#c);return 1;}}while(0)
int main(void){
    int checks=0;HfApi fake;memset(&fake,0,sizeof fake);
    fake.size=sizeof fake;fake.version=16;fake.build_id=fake_build;fake.read=fake_read;fake.global=fake_global;fake.get_live=fake_live;
    CHECK(bf4hud_bridge_abi()==0);
    target_build="wrong-build";CHECK(hellforge_mod_init(&fake,(HfMod*)1)==1);CHECK(bf4hud_bridge_abi()==0);
    target_build="25480438";CHECK(hellforge_mod_init(&fake,(HfMod*)1)==0);CHECK(bf4hud_bridge_abi()==1);
    pm=(uintptr_t)alloc(0x430);local_user=(uintptr_t)alloc(0xb3a0);em=(uintptr_t)alloc(0xf32f18+24*4);
    gm=(uintptr_t)alloc(0x40);hm=(uintptr_t)alloc(0x1080);wm=(uintptr_t)alloc(0x80);im=(uintptr_t)alloc(0x80);
    cells[0]=pm;cells[1]=local_user;cells[2]=em;cells[3]=gm;cells[4]=hm;cells[5]=wm;cells[6]=im;
    put32(gm+8,1);put32(pm+0x84,1);put64(pm+0x2c8,0xabc);put64(local_user+0xb398,0xabc);
    put32(pm+0x2e0,3);put32(pm+0x3a8,77);
    two_map(em+0xf1aeb0,1234,0,4321,1);two_map(em+0xf22ec8,77,0,99,1);
    Descriptor avatar={UINT64_C(0x4d1c334d294dfa97),1234,10,77,1};
    Descriptor gun={UINT64_C(0x1122334455667788),4321,11,99,1};
    memcpy((void*)(em+0xf32f18),&avatar,sizeof avatar);memcpy((void*)(em+0xf32f18+24),&gun,sizeof gun);
    map(hm+0x1030,1234,0);put32(hm+0x1020,1);
    uintptr_t health=(uintptr_t)alloc(0x1b8),maximum=(uintptr_t)alloc(0x1c);
    put64(hm+0x1058,health);put64(hm+0x1060,maximum);put32(health+0x14,75);put32(health+0x19c,0);put32(maximum+0x14,100);
    map(wm+0x30,1234,0);uintptr_t hands=(uintptr_t)alloc(0x1d0);put64(wm+0x60,hands);put32(hands,4321);
    map(im+0x28,1234,0);uintptr_t inventory=(uintptr_t)alloc(0x30);put64(im+0x50,inventory);put32(inventory,4321);put32(inventory+0x1c,1);
    Bf4Snapshot s;CHECK(bf4hud_snapshot(&s,sizeof s,0)==1);CHECK(s.status==10&&s.in_mission==1);
    CHECK(s.avatar==1234&&s.network==77&&s.held==4321&&s.weapon.network==99);
    CHECK(!strcmp(s.peer,"0000000000000abc"));CHECK(s.health==75&&s.health_max==100&&s.life==0);
    CHECK(s.weapon.magazine==35&&s.inventory[0].magazine==35);CHECK(settings_calls==4);
    CHECK(s.read_calls<200);CHECK(bf4hud_snapshot(&s,sizeof s-1,0)==0);
    capacity=7;CHECK(bf4hud_snapshot(&s,sizeof s,.5)==1&&s.weapon.magazine==35);
    CHECK(bf4hud_snapshot(&s,sizeof s,1.1)==1&&s.weapon.magazine==7);CHECK(settings_calls==8);
    Bf4Item child;CHECK(bf4hud_network_item(99,&child,sizeof child)==1&&child.entity==4321);
    CHECK(bf4hud_network_item(32767,&child,sizeof child)==0);
    put32(gm+8,0);CHECK(bf4hud_snapshot(&s,sizeof s,2)==1&&s.status==1&&s.avatar==0);
    put32(gm+8,1);put64(local_user+0xb398,0xdef);CHECK(bf4hud_snapshot(&s,sizeof s,3)==1&&s.status==3&&s.avatar==0);
    put64(local_user+0xb398,0xabc);put32(em+0xf32f18+16,78);CHECK(bf4hud_snapshot(&s,sizeof s,4)==1&&s.status==3&&s.avatar==0);
    put32(em+0xf32f18+16,77);put32(em+0xf32f18+8,9999);CHECK(bf4hud_snapshot(&s,sizeof s,5)==1&&s.avatar==0);
    CHECK(hellforge_mod_unload((HfMod*)1,0)==0&&bf4hud_bridge_abi()==0);
    CHECK(bf4hud_snapshot(&s,sizeof s,6)==0);
    for(int i=0;i<block_count;i++)free(blocks[i]);
    printf("Native bridge: %d checks passed\n",checks);return 0;
}
