/* BF4 Holo HUD read-only HellForge SDK bridge. No gameplay writes or hooks. */
#include "hellforge_mod.h"
#include <string.h>
#include <stdio.h>
#include <math.h>
static const HfApi* api;
static HfMod* owner;
static int ready;
static uint32_t reads;
static double sample_time;
static uint32_t cache_cursor;
#define EXPORT __declspec(dllexport)
/* All memory is copied through the SDK's checked reader. No engine pointer escapes to Lua. */
static int rd(uintptr_t at,void* out,size_t n){
    if(!ready || !api || !out || !n || n>4096 || at<65536 || at>UINT64_C(0x7fffffffffff)-n || ++reads>1024)return 0;
    return api->read(at,out,n)==0;
}
static int ptr(uintptr_t at,uintptr_t* out){return rd(at,out,8)&&*out>=65536&&*out<UINT64_C(0x7fffffffffff);}
static int u32(uintptr_t at,uint32_t* out){return rd(at,out,4);}
static uintptr_t global(const char* name){uintptr_t v=0,cell=api->global(owner,name);return cell&&ptr(cell,&v)?v:0;}
static int lookup(uintptr_t map,uint32_t key,uint32_t* result){
    struct {uint64_t data;uint32_t capacity,empty,multiplier;} h;
    if(!key||!rd(map,&h,20)||!h.capacity||h.capacity>1048576||h.data<65536)return 0;
    uint32_t start=key*h.multiplier;
    for(uint32_t i=0;i<64&&i<h.capacity;i++){
        uint32_t row[2];uintptr_t at=(uintptr_t)h.data+8*((start+i)%h.capacity);
        if(!rd(at,row,sizeof row))return 0;
        if(row[0]==key){*result=row[1];return row[1]<1048576;}
        if(row[0]==h.empty)return 0;
    }
    return 0;
}
typedef struct Descriptor {uint64_t resource;uint32_t entity,unit,network,flags;} Descriptor;
static int descriptor(uintptr_t em,uint32_t entity,Descriptor* out){
    uint32_t index;
    return entity&&lookup(em+0xf1aeb0,entity,&index)&&rd(em+0xf32f18+(uintptr_t)index*24,out,sizeof *out)
        &&out->entity==entity&&out->network<32767;
}
/* Fixed public ABI: optional numeric values use -1; validity never inferred from zero. */
typedef struct Bf4Item {
    uint32_t entity,network,unit,flags;
    char resource[24];
    float magazine,feed0,feed1,heat,deposit;
} Bf4Item;
typedef struct Bf4Snapshot {
    uint32_t size,abi,status,in_mission;
    uint32_t avatar,network,unit,life,selection,held;
    int32_t health,health_max;
    char peer[24];
    Bf4Item inventory[4];
    Bf4Item weapon;
    uint32_t read_calls;
} Bf4Snapshot;
static int field(uint64_t resource,const HfField* f,float* out){
    HfLiveValue v;
    if(api->get_live(owner,resource,f,&v)&&v.now.type==f->type&&isfinite(v.now.number)
        &&v.now.number>=0&&v.now.number<1000000){*out=(float)v.now.number;return 1;}
    return 0;
}
typedef struct SettingsCache {uint64_t resource;double at;float magazine,feed0,feed1,heat;} SettingsCache;
static SettingsCache cache[64];
static SettingsCache* settings(uint64_t resource){
    SettingsCache* c=0;
    for(int i=0;i<64;i++)if(cache[i].resource==resource){c=&cache[i];break;}
    if(c&&sample_time>=c->at&&sample_time-c->at<1)return c;
    if(!c)c=&cache[(cache_cursor++)%64];
    c->resource=resource;c->at=sample_time;c->magazine=c->feed0=c->feed1=c->heat=-1;
    static const HfField mag=HF_FIELD(WeaponMagazine,capacity);
    static const HfField f0=HF_FIELD(WeaponRounds,feed_capacity_1);
    static const HfField f1=HF_FIELD(WeaponRounds,feed_capacity_2);
    static const HfField heat=HF_FIELD(WeaponHeat,capacity);
    (void)field(resource,&mag,&c->magazine);(void)field(resource,&f0,&c->feed0);
    (void)field(resource,&f1,&c->feed1);(void)field(resource,&heat,&c->heat);
    return c;
}
static void item(uintptr_t em,uint32_t entity,Bf4Item* out){
    Descriptor d;memset(out,0,sizeof *out);out->magazine=out->feed0=out->feed1=out->heat=out->deposit=-1;
    if(!descriptor(em,entity,&d))return;
    out->entity=entity;out->network=d.network;out->unit=d.unit;out->flags=d.flags;
    snprintf(out->resource,sizeof out->resource,"%016llx",(unsigned long long)d.resource);
    SettingsCache* c=settings(d.resource);
    out->magazine=c->magazine;out->feed0=c->feed0;out->feed1=c->feed1;out->heat=c->heat;

}
EXPORT uint32_t bf4hud_bridge_abi(void){return ready?1:0;}
EXPORT int bf4hud_snapshot(Bf4Snapshot* out,uint32_t size,double now){
    if(!out||size!=sizeof *out||!isfinite(now)||now<0)return 0;
    sample_time=now;
    Bf4Snapshot s;memset(&s,0,sizeof s);s.size=sizeof s;s.abi=1;s.health=s.health_max=-1;reads=0;
    if(!ready){*out=s;return 0;}
    uintptr_t pm=global("PlayerManager"),local=global("LocalUser"),em=global("EntityManager"),gm=global("GameMode");
    uint32_t mode=0,count=0;uint64_t peer=0;
    if(!gm||!u32(gm+8,&mode)||mode!=1){s.status=1;*out=s;return 1;}
    s.in_mission=1;
    if(!pm||!local||!em||!u32(pm+0x84,&count)||!count||count>4||!rd(local+0xb398,&peer,8)||!peer){s.status=2;*out=s;return 1;}
    int matched=0;uint32_t network=32767,life=0;
    for(uint32_t i=0;i<count;i++){
        uint64_t p=0;if(!rd(pm+0x2c8+0x38*i,&p,8))continue;
        if(p==peer){matched++;if(!u32(pm+0x3a8+0x20*i,&network)||!u32(pm+0x2e0+0x38*i,&life)){matched=0;break;}}
    }
    uint32_t index;Descriptor avatar;
    if(matched!=1||network>=32767||life!=3||!lookup(em+0xf22ec8,network,&index)
        ||!rd(em+0xf32f18+(uintptr_t)index*24,&avatar,sizeof avatar)||avatar.network!=network
        ||avatar.resource!=UINT64_C(0x4d1c334d294dfa97)||!(avatar.flags&1)) {s.status=3;*out=s;return 1;}
    s.avatar=avatar.entity;s.network=network;s.unit=avatar.unit;s.life=life;
    snprintf(s.peer,sizeof s.peer,"%016llx",(unsigned long long)peer);
    uintptr_t hm=global("HealthManager"),records=0,ext=0;
    if(hm&&lookup(hm+0x1030,s.avatar,&index)&&ptr(hm+0x1058,&records)){
        uint32_t used=0,life_state=99;
        if(u32(hm+0x1020,&used)&&index<used){
            (void)rd(records+(uintptr_t)index*0x1b8+0x14,&s.health,4);
            if(u32(records+(uintptr_t)index*0x1b8+0x19c,&life_state))s.life=life_state;
            if(ptr(hm+0x1060,&ext))(void)rd(ext+(uintptr_t)index*0x1c+0x14,&s.health_max,4);
        }
    }
    uintptr_t im=global("InventoryManager"),wm=global("WielderManager"),rows=0,slots=0;
    uint32_t inventory_ids[4]={0,0,0,0};uintptr_t inventory_row=0,hand_at=0;
    if(im&&lookup(im+0x28,s.avatar,&index)&&ptr(im+0x50,&rows)){
        inventory_row=rows+(uintptr_t)index*0x30;
        if(!rd(inventory_row,inventory_ids,sizeof inventory_ids)||!u32(inventory_row+0x1c,&s.selection)){s.status=4;*out=s;return 1;}
        for(int i=0;i<4;i++)if(inventory_ids[i])item(em,inventory_ids[i],&s.inventory[i]);
    }
    if(wm&&lookup(wm+0x30,s.avatar,&index)&&ptr(wm+0x60,&slots)){
        hand_at=slots+(uintptr_t)index*0x1d0;
        if(u32(hand_at,&s.held)&&s.held&&s.held!=s.avatar)item(em,s.held,&s.weapon);
    }
    /* Reject a mixed snapshot if identities changed while records were copied. */
    uint32_t again=0;Descriptor check;
    if(!descriptor(em,s.avatar,&check)||check.network!=network||check.resource!=avatar.resource
        ||(hand_at&&(!u32(hand_at,&again)||again!=s.held))){s.status=5;memset(&s.weapon,0,sizeof s.weapon);s.avatar=0;*out=s;return 1;}
    if(inventory_row){uint32_t ids[4];if(!rd(inventory_row,ids,sizeof ids)||memcmp(ids,inventory_ids,sizeof ids)){s.status=5;s.avatar=0;*out=s;return 1;}}
    s.status=10;s.read_calls=reads;*out=s;return 1;
}
EXPORT int bf4hud_network_item(uint32_t network,Bf4Item* out,uint32_t size){
    if(!ready||!out||size!=sizeof *out||network>=32767)return 0;
    reads=0;uintptr_t em=global("EntityManager");uint32_t index;Descriptor d;
    if(!em||!lookup(em+0xf22ec8,network,&index)||!rd(em+0xf32f18+(uintptr_t)index*24,&d,sizeof d)
        ||d.network!=network)return 0;
    item(em,d.entity,out);return out->entity==d.entity&&out->network==network;
}
HF_MOD_EXPORT int hellforge_mod_init(const HfApi* in,HfMod* mod){
    if(!in||in->version<16||in->size<offsetof(HfApi,global)+sizeof(void*)||!in->read||!in->global||!in->get_live
        ||!in->build_id||strcmp(in->build_id(),"25480438"))return 1;
    api=in;owner=mod;ready=1;return 0;
}
HF_MOD_EXPORT int hellforge_mod_unload(HfMod* mod,uint32_t reason){(void)mod;(void)reason;ready=0;api=0;owner=0;return 0;}
