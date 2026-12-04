/* SPDX-License-Identifier: GPL-2.0-or-later */
#include "../native/playable_win32.c"
#include <stdio.h>

static playableTriangleBatchRecord sampleTriangle(void) {
    playableTriangleBatchRecord value;
    int corner;
    ZeroMemory(&value,sizeof(value));
    value.baseTextureSlot=5;value.lightmapTextureSlot=-1;
    value.fallbackRed=value.fallbackGreen=value.fallbackBlue=255;
    value.vertex[0][0]=value.vertex[1][0]=value.vertex[2][0]=4.0f;
    value.vertex[0][1]=-2.0f;value.vertex[1][1]=2.0f;value.vertex[2][1]=0.0f;
    value.vertex[0][2]=value.vertex[1][2]=-2.0f;value.vertex[2][2]=2.0f;
    for(corner=0;corner<3;++corner) {
        value.vertex[corner][3]=0.5f;value.vertex[corner][4]=0.5f;
        value.vertex[corner][7]=1.0f;
        memset(value.vertexColor[corner],255,4);
    }
    return value;
}
static int drawSample(playableTriangleBatchRecord *value,int cached,uint32_t *outputPixels) {
    int drawn;
    playable_window_begin_frame(0,0,0);
    if(cached) drawn=playable_window_draw_world_triangle_batch_cached((const unsigned char *)value,sizeof(*value),1,
        0,0,0,0,1,0,0,0,1,1,0,0,64,64,64,1);
    else drawn=playable_window_draw_world_triangle_batch((const unsigned char *)value,sizeof(*value),1,
        0,0,0,0,1,0,0,0,1,1,0,0,64,64,64,1);
    if(drawn!=1 || mq_glGetError()!=GL_NO_ERROR) return 0;
    mq_glReadPixels(0,0,128,128,GL_BGRA_EXT,GL_UNSIGNED_BYTE,outputPixels);
    return mq_glGetError()==GL_NO_ERROR;
}
int main(void) {
    static const unsigned char red[4]={255,30,40,255},blue[4]={30,40,255,255};
    static const unsigned char uvTexture[8]={255,30,40,255,30,40,255,255};
    uint32_t reference[128*128],actual[128*128],changed[128*128];
    playableTriangleBatchRecord value=sampleTriangle();
    SetEnvironmentVariableA("MQ3_RENDERER","hardware");
    SetEnvironmentVariableA("MQ3_GPU_STATIC_BUFFERS","1");
    SetEnvironmentVariableA("MQ3_GPU_UV_MATRIX","1");
    if(!playable_window_create(128,128) || !hardwareRenderer) return 1;
    if(!playable_window_upload_texture(5,red,1,1)) return 2;
    if(!drawSample(&value,0,reference) || !drawSample(&value,1,actual) ||
            memcmp(reference,actual,sizeof(actual))) return 3;
    if(mq_glGenBuffers && mq_glBufferData && !hardwareStaticBatchFind((const unsigned char *)&value,1)) return 4;
    value.vertexColor[0][0]=value.vertexColor[1][0]=value.vertexColor[2][0]=128;
    playable_window_invalidate_world_triangle_batch((const unsigned char *)&value);
    if(!drawSample(&value,0,reference) || !drawSample(&value,1,changed) ||
            memcmp(reference,changed,sizeof(changed)) || !memcmp(actual,changed,sizeof(changed))) return 5;
    {
        unsigned int version=hardwareStaticTextureVersion,uploads=hardwareStaticUploads;
        if(!playable_window_upload_texture(5,blue,1,1)) return 6;
        if(hardwareStaticTextureVersion!=version) return 14;
        if(!drawSample(&value,0,reference) || !drawSample(&value,1,actual) ||
                memcmp(reference,actual,sizeof(actual)) || !memcmp(changed,actual,sizeof(actual))) return 7;
        if(hardwareStaticUploads!=uploads) return 15;
    }
    if(!playable_window_upload_texture(5,uvTexture,2,1) || !playable_window_gpu_uv_matrix_available()) return 9;
    value=sampleTriangle();
    { int corner;for(corner=0;corner<3;++corner) value.vertex[corner][3]=0.75f; }
    if(!drawSample(&value,0,reference)) return 10;
    { int corner;for(corner=0;corner<3;++corner) value.vertex[corner][3]=0.5f; }
    playable_window_begin_frame(0,0,0);
    if(!playable_window_begin_gpu_uv_matrix(1,0,0,1,0.25,0)) return 11;
    if(playable_window_draw_world_triangle_batch((const unsigned char *)&value,sizeof(value),1,
            0,0,0,0,1,0,0,0,1,1,0,0,64,64,64,1)!=1) return 12;
    playable_window_end_gpu_uv_matrix();
    mq_glReadPixels(0,0,128,128,GL_BGRA_EXT,GL_UNSIGNED_BYTE,actual);
    if(mq_glGetError()!=GL_NO_ERROR || memcmp(reference,actual,sizeof(actual))) return 13;
    {
        unsigned int version=hardwareStaticTextureVersion;
        playable_window_release_texture(5);
        if(hardwareStaticTextureVersion!=version+1u ||
                hardwareStaticBatchFind((const unsigned char *)&value,1)) return 16;
        if(!playable_window_upload_texture(5,red,1,1) ||
                hardwareStaticTextureVersion!=version+2u) return 17;
    }
    playable_window_shutdown();
    if(hardwareStaticBatches[0].buffer || hardwareStaticBatches[1].buffer ||
            hardwareStaticBatches[2].buffer || hardwareStaticBatches[3].buffer) return 8;
    puts("PASS: retained GPU vertex buffer and affine UV matrix pixels, invalidation and teardown");
    return 0;
}
