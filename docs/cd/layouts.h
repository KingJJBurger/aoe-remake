#pragma once
#include <stdint.h>
#pragma pack(push,1)
typedef struct {
    uint8_t bytes, ext_attr;                    // 0,1
    uint32_t lba, lba_be, length, length_be;    // 2,6,10,14
    uint8_t stamp[7], flags, unit, gap;         // 18,25,26,27
    uint16_t volume, volume_be;                 // 28,30
    uint8_t name_size;                          // 32
} IsoDir;
typedef struct {
    uint8_t copyright[40], version[4], family[12]; // 0,40,44
    uint32_t tables, data_offset;                  // 56,60
} Drs;
typedef struct { char reversed[4]; uint32_t offset, count; } DrsTable; // 0,4,8
typedef struct { uint32_t id, offset, length; } DrsFile; // 0,4,8
typedef struct { char version[4]; uint32_t count; char comment[24]; } Slp; // 0,4,8
typedef struct {
    uint32_t commands, edges, UNKNOWN8, UNKNOWN12; // 0,4,8,12
    int32_t w,h,x,y;                              // 16,20,24,28
} Frame;
typedef struct { uint16_t left,right; } Edge; // 0,2
typedef struct { char tag[4]; uint32_t bytes; } Chunk; // 0,4
typedef struct {
    uint16_t format, channels; uint32_t hz, bytes_per_sec; // 0,2,4,8
    uint16_t align,bits;                                  // 12,14
} WaveFmt;
typedef struct { char version[4], name[256]; uint32_t count; } Campaign; // 0,4,260
typedef struct {
    uint32_t size, offset; char title[255], filename[255]; // 0,4,8,263
    uint8_t UNKNOWN518[2];                                 // 518
} Mission;
typedef struct {
    char version[4]; uint32_t header_size, UNKNOWN8, UNKNOWN12, text_size; // 0,4,8,12,16
} Scenario;
typedef struct { uint8_t terrain, height_candidate, UNKNOWN2; } Cell; // 0,1,2
typedef struct {
    float x,y,z; int32_t instance; uint16_t type; // 0,4,8,12,16
    uint8_t UNKNOWN18; float UNKNOWN19;            // 18,19
} Placement;
typedef struct {
    uint16_t length; char name[10]; float UNKNOWN12,UNKNOWN16;
    int16_t UNKNOWN20,UNKNOWN22; uint8_t UNKNOWN24; uint16_t count;
    uint8_t UNKNOWN27[9]; int32_t UNKNOWN36[9]; float UNKNOWN72;
    uint32_t extra;
} ScenarioPlayer;
#pragma pack(pop)

#pragma pack(push,1)
typedef struct { char version[8]; uint16_t rows, terrains; } DatHeader; // 0,8,10
typedef struct { char name[30]; int16_t id,UNKNOWN32; uint8_t UNKNOWN34[2]; } Color;
typedef struct { uint16_t id; int16_t UNKNOWN2; uint16_t count; uint32_t UNKNOWN6; } Sound;
typedef struct { char name[13]; int32_t drs; int16_t UNKNOWN17; } Sample; // 0,13,17
typedef struct {
    char name[21],file[13]; int32_t slp; uint8_t UNKNOWN38[14]; // 0,21,34,38
    uint16_t extra; int16_t sound; uint8_t flag;                // 52,54,56
    uint16_t frames,angles; float UNKNOWN61[3];                 // 57,59,61
    uint8_t UNKNOWN73; uint16_t id; uint8_t UNKNOWN76;          // 73,74,76
} Graphic;
typedef struct {
    uint16_t UNKNOWN0; char name[13],file[13]; // 0,2,15
    int32_t slp,UNKNOWN32,UNKNOWN36; uint8_t UNKNOWN40[5]; // 28,32,36,40
} Surface;
typedef struct { char name[31]; uint16_t count; } EffectGroup; // 0,31
typedef struct { uint8_t op; int16_t a,b,c; float d; } Effect; // 0,1,3,5,7
typedef struct {
    uint8_t UNKNOWN0; char name[20]; uint16_t count; int16_t effect; // 0,1,21,23
} Civ;
typedef struct {
    uint8_t type; uint16_t len,id; int16_t text,text2,category; // 0,1,3,5,7,9
    uint8_t UNKNOWN11[7]; int16_t hp; float sight;              // 11,18,20
    uint8_t UNKNOWN24; float UNKNOWN25,UNKNOWN29,UNKNOWN33;
    int16_t UNKNOWN37,UNKNOWN39; uint8_t UNKNOWN41,UNKNOWN42;
    int16_t UNKNOWN43; uint8_t UNKNOWN45; int16_t UNKNOWN46; uint8_t op2;
    int16_t UNKNOWN49[4]; uint32_t UNKNOWN57[2]; uint8_t UNKNOWN65[2];
    int16_t grid_index; uint8_t UNKNOWN69; int16_t capacity;
    uint32_t UNKNOWN72; uint8_t UNKNOWN76[5]; uint32_t UNKNOWN81;
    uint8_t UNKNOWN85; uint32_t UNKNOWN86[3]; uint8_t UNKNOWN98[6];
    uint32_t UNKNOWN104[3]; uint8_t UNKNOWN116[3][7], count; // 116,137
} ObjectPrefix;
typedef struct {
    uint16_t id; float speed; uint8_t UNKNOWN6[17],UNKNOWN23[6]; // 0,2,6,23
    float work; int16_t targets[2]; uint8_t UNKNOWN37[6]; uint16_t tasks; // 29,33,37,43
} ActionPrefix;
typedef struct {
    int16_t UNKNOWN0,UNKNOWN2; uint8_t UNKNOWN4; int16_t UNKNOWN5[8]; // 0,2,4,5
    float UNKNOWN21[3]; uint8_t UNKNOWN33[26]; // 21,33
} Task;
typedef struct { int16_t category,value; } ClassValue; // 0,2
typedef struct {
    int16_t UNKNOWN0; float range,radius,interval; int16_t projectile; // 0,2,6,10,14
    uint8_t UNKNOWN16[24]; int16_t UNKNOWN40,UNKNOWN42; float UNKNOWN44,UNKNOWN48;
} Combat;
typedef struct { int16_t resource,amount,flag; } Cost; // 0,2,4
typedef struct { Cost cost[3]; int16_t duration,host; uint8_t UNKNOWN22[3]; } Production;
typedef struct { int16_t resource,amount; uint8_t flag; } TechCost; // 0,2,4
typedef struct {
    int16_t prerequisites[4]; TechCost cost[3]; // 0,8
    int16_t minimum,host,text,text2,duration,effect,UNKNOWN35,icon; // 23 .. 37 step 2
    int8_t UNKNOWN39; int32_t UNKNOWN40[3]; uint16_t length; // 39,40,52
} Research;
#pragma pack(pop)

#pragma pack(push,1)
typedef uint32_t VA32;
typedef struct {
    uint8_t UNKNOWN0[0x10]; int16_t object_id,second_id,category; uint8_t UNKNOWN16[0x10];
    int16_t hp; float sight; uint8_t UNKNOWN2c[4]; float UNKNOWN30,UNKNOWN34;
    uint8_t UNKNOWN38[0x1a],op2,UNKNOWN53[0x13];
    int16_t grid_index; uint8_t UNKNOWN68[0x14];
    int16_t capacity; uint8_t UNKNOWN7e[0x3a];
    float speed; uint8_t UNKNOWNbc[8]; float UNKNOWNc4; uint8_t UNKNOWNc8[0x1c];
    float work; int16_t targets[2]; uint8_t UNKNOWNec[0x14];
    uint8_t base,UNKNOWN101; int16_t defense_count; VA32 defense;
    int16_t attack_count; uint8_t UNKNOWN10a[2]; VA32 attacks;
    int16_t factor_index; uint8_t UNKNOWN112[2];
    float range,radius; uint8_t UNKNOWN11c[4];
    float interval; int16_t projectile,threshold; // 0x120,0x124,0x126
} Prototype32;
typedef struct {
    VA32 vtable; uint32_t id; VA32 proto,owner;
    uint8_t UNKNOWN10[12]; VA32 cell;
    uint8_t UNKNOWN20[16]; float hp; uint8_t UNKNOWN34[4];
    float x,y; uint8_t UNKNOWN40[4]; float amount; uint8_t state;
} Instance32;
typedef struct {
    VA32 vtable; uint32_t now,prior,delta,UNKNOWN10,stamp;
    float speed; uint8_t flag,return_code,UNKNOWN1e[0x1e];
    int16_t count; uint8_t UNKNOWN3e[2]; VA32 players;
    uint8_t UNKNOWN44[0x14]; VA32 subsystem,subsystem2;
    uint8_t UNKNOWN60[0x18]; uint32_t seed; uint8_t UNKNOWN7c[8];
    float seconds;
} World32;
typedef struct { int32_t dy,left,right; } Span32;
typedef struct {
    uint32_t world_time,turn,visible,checksum,position,actions,obstruction,random;
} Sync32;
typedef struct {
    uint8_t UNKNOWN0[0x10270]; uint32_t turn;
    uint8_t UNKNOWN10274[0x14]; uint32_t index,enabled;
    uint8_t UNKNOWN10290[0x1b8]; uint32_t inhibit;
    uint8_t UNKNOWN1044c[0x2c]; uint16_t limit;
    uint8_t UNKNOWN1047a[0x10e]; VA32 clock,sync;
    uint8_t UNKNOWN10590[0x7c]; int32_t mode;
    uint8_t UNKNOWN10610[0x34]; uint8_t delay;
    uint8_t UNKNOWN10645[0x143]; uint32_t status[10];
    uint8_t UNKNOWN107b0[0x14]; uint16_t last,first;
    uint8_t UNKNOWN107c8[12]; uint32_t turns[10];
} CommView32;
#pragma pack(pop)

#pragma pack(push,1)
typedef struct { uint32_t first,second; } EdgePair; // 0,4
typedef struct { uint8_t y,left,right; } EdgeRun; // 0,1,2
typedef struct {
    int16_t a,b; uint8_t slope,terrain_height; // 0,2,4,5
    uint8_t UNKNOWN6[3],mark,UNKNOWN10[14];  // 6,9,10
} Tile32;
typedef struct { uint8_t r,g,b,flags; } PaletteEntry; // 0,1,2,3
#pragma pack(pop)

#pragma pack(push,1)
typedef struct {
    VA32 name; int16_t prerequisites[4],minimum; // 0,4,c
    int16_t resource[3],amount[3]; uint8_t flags[3],UNKNOWN1d; // e,14,1a,1d
    int16_t duration,effect,UNKNOWN22,icon; // 1e,20,22,24
    int8_t UNKNOWN26,UNKNOWN27; int16_t host,text,text2,UNKNOWN2e;
    int32_t UNKNOWN30[3];
} Research32;
typedef struct { float progress; int16_t state,UNKNOWN6; } ResearchState32;
typedef struct { VA32 rows; int16_t count,UNKNOWN6; VA32 defs,player; } ResearchList32;
typedef struct { uint8_t op,UNKNOWN1; int16_t a,b,c; float d; } Effect32;
typedef struct { uint8_t UNKNOWN0[0x24]; int16_t count,UNKNOWN26; VA32 ops; } EffectGroup32;
#pragma pack(pop)
