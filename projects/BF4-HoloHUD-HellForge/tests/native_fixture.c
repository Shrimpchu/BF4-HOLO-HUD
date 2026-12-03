/* Initializes the real bridge DLL with a checked synthetic SDK vtable. */
#include "native_test.c"
static HfApi fixture_api;
EXPORT int bf4hud_fixture_setup(void* init_address){
    memset(&fixture_api,0,sizeof fixture_api);fixture_api.size=sizeof fixture_api;fixture_api.version=16;
    fixture_api.build_id=fake_build;fixture_api.read=fake_read;fixture_api.global=fake_global;fixture_api.get_live=fake_live;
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

    int (*initialize)(const HfApi*,HfMod*)=(int (*)(const HfApi*,HfMod*))init_address;
    return initialize(&fixture_api,(HfMod*)1);
}
EXPORT void bf4hud_fixture_free(void){for(int i=0;i<block_count;i++)free(blocks[i]);block_count=0;}
