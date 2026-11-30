/* SPDX-License-Identifier: GPL-2.0-or-later
 * A small render-path probe: two packed MD3 frames stay in GPU buffers while
 * a vertex shader interpolates and applies the entity transform. */
#include "../native/playable_win32.c"
#include <stdio.h>

#define MD3_GL_VERTEX_SHADER 0x8B31
#define MD3_GL_FRAGMENT_SHADER 0x8B30
#define MD3_GL_COMPILE_STATUS 0x8B81
#define MD3_GL_LINK_STATUS 0x8B82
#define MD3_GL_STATIC_DRAW 0x88E4
#define MD3_GL_SHORT 0x1402
typedef GLuint (APIENTRY *md3CreateShaderFn)(GLenum);
typedef void (APIENTRY *md3ShaderSourceFn)(GLuint,GLsizei,const char *const *,const GLint *);
typedef void (APIENTRY *md3CompileShaderFn)(GLuint);
typedef void (APIENTRY *md3GetShaderivFn)(GLuint,GLenum,GLint *);
typedef GLuint (APIENTRY *md3CreateProgramFn)(void);
typedef void (APIENTRY *md3AttachShaderFn)(GLuint,GLuint);
typedef void (APIENTRY *md3BindAttribLocationFn)(GLuint,GLuint,const char *);
typedef void (APIENTRY *md3LinkProgramFn)(GLuint);
typedef void (APIENTRY *md3GetProgramivFn)(GLuint,GLenum,GLint *);
typedef void (APIENTRY *md3UseProgramFn)(GLuint);
typedef GLint (APIENTRY *md3GetUniformLocationFn)(GLuint,const char *);
typedef void (APIENTRY *md3Uniform1fFn)(GLint,GLfloat);
typedef void (APIENTRY *md3Uniform3fFn)(GLint,GLfloat,GLfloat,GLfloat);
typedef void (APIENTRY *md3UniformMatrix3fvFn)(GLint,GLsizei,GLboolean,const GLfloat *);
typedef void (APIENTRY *md3VertexAttribPointerFn)(GLuint,GLint,GLenum,GLboolean,GLsizei,const GLvoid *);
typedef void (APIENTRY *md3EnableVertexAttribArrayFn)(GLuint);
typedef void (APIENTRY *md3DisableVertexAttribArrayFn)(GLuint);
typedef void (APIENTRY *md3DeleteShaderFn)(GLuint);
typedef void (APIENTRY *md3DeleteProgramFn)(GLuint);

static const char *vertexSource=
    "#version 120\n"
    "attribute vec3 oldPosition; uniform float backlerp; uniform vec3 origin; uniform mat3 axes;\n"
    "varying vec4 shade;\n"
    "void main(){ vec3 local=mix(gl_Vertex.xyz,oldPosition,backlerp)*(1.0/64.0);\n"
    "  gl_Position=gl_ModelViewProjectionMatrix*vec4(origin+axes*local,1.0);shade=gl_Color;}\n";
static const char *fragmentSource=
    "#version 120\n"
    "varying vec4 shade;void main(){gl_FragColor=shade;}\n";
typedef struct packedVertex_s { int16_t xyz[3];uint16_t normal; } packedVertex;

static playableTriangleBatchRecord referenceTriangle(void) {
    playableTriangleBatchRecord value;
    int corner;
    ZeroMemory(&value,sizeof(value));
    value.baseTextureSlot=value.lightmapTextureSlot=-1;
    value.fallbackRed=255;value.fallbackGreen=value.fallbackBlue=0;
    value.vertex[0][0]=value.vertex[1][0]=value.vertex[2][0]=4.0f;
    value.vertex[0][1]=-2.0f;value.vertex[1][1]=2.0f;value.vertex[2][1]=0.0f;
    value.vertex[0][2]=value.vertex[1][2]=-2.0f;value.vertex[2][2]=2.0f;
    for(corner=0;corner<3;++corner) {
        value.vertex[corner][7]=1.0f;
        memset(value.vertexColor[corner],255,4);
    }
    return value;
}
static void setupReferenceProjection(void) {
    const GLdouble matrix[16]={0,0,1,1,1,0,0,0,0,1,0,0,0,0,-2,0};
    playableGlViewport(0,0,128,128);
    playableGlMatrixMode(GL_PROJECTION);mq_glLoadMatrixd(matrix);
    playableGlMatrixMode(GL_MODELVIEW);playableGlLoadIdentity();
}
int main(void) {
    static const packedVertex fresh[3]={{{320,-128,-128},0},{{320,128,-128},0},{{320,0,128},0}};
    static const packedVertex old[3]={{{192,-128,-128},0},{{192,128,-128},0},{{192,0,128},0}};
    const GLfloat identity[9]={1,0,0,0,1,0,0,0,1};
    uint32_t reference[128*128],actual[128*128];
    playableTriangleBatchRecord triangle=referenceTriangle();
    md3CreateShaderFn createShader;
    md3ShaderSourceFn shaderSource;
    md3CompileShaderFn compileShader;
    md3GetShaderivFn getShaderiv;
    md3CreateProgramFn createProgram;
    md3AttachShaderFn attachShader;
    md3BindAttribLocationFn bindAttrib;
    md3LinkProgramFn linkProgram;
    md3GetProgramivFn getProgramiv;
    md3UseProgramFn useProgram;
    md3GetUniformLocationFn getUniform;
    md3Uniform1fFn uniform1f;
    md3Uniform3fFn uniform3f;
    md3UniformMatrix3fvFn uniformMatrix;
    md3VertexAttribPointerFn attribPointer;
    md3EnableVertexAttribArrayFn enableAttrib;
    md3DisableVertexAttribArrayFn disableAttrib;
    md3DeleteShaderFn deleteShader;
    md3DeleteProgramFn deleteProgram;
    GLuint vertex,fragment,program,buffers[2];
    GLint status;
#define LOAD(type,name,symbol) name=(type)hardwareProc(symbol);if(!name) return 2
    SetEnvironmentVariableA("MQ3_RENDERER","hardware");
    if(!playable_window_create(128,128) || !hardwareRenderer || !mq_glGenBuffers || !mq_glBufferData) return 1;
    LOAD(md3CreateShaderFn,createShader,"glCreateShader");
    LOAD(md3ShaderSourceFn,shaderSource,"glShaderSource");
    LOAD(md3CompileShaderFn,compileShader,"glCompileShader");
    LOAD(md3GetShaderivFn,getShaderiv,"glGetShaderiv");
    LOAD(md3CreateProgramFn,createProgram,"glCreateProgram");
    LOAD(md3AttachShaderFn,attachShader,"glAttachShader");
    LOAD(md3BindAttribLocationFn,bindAttrib,"glBindAttribLocation");
    LOAD(md3LinkProgramFn,linkProgram,"glLinkProgram");
    LOAD(md3GetProgramivFn,getProgramiv,"glGetProgramiv");
    LOAD(md3UseProgramFn,useProgram,"glUseProgram");
    LOAD(md3GetUniformLocationFn,getUniform,"glGetUniformLocation");
    LOAD(md3Uniform1fFn,uniform1f,"glUniform1f");
    LOAD(md3Uniform3fFn,uniform3f,"glUniform3f");
    LOAD(md3UniformMatrix3fvFn,uniformMatrix,"glUniformMatrix3fv");
    LOAD(md3VertexAttribPointerFn,attribPointer,"glVertexAttribPointer");
    LOAD(md3EnableVertexAttribArrayFn,enableAttrib,"glEnableVertexAttribArray");
    LOAD(md3DisableVertexAttribArrayFn,disableAttrib,"glDisableVertexAttribArray");
    LOAD(md3DeleteShaderFn,deleteShader,"glDeleteShader");
    LOAD(md3DeleteProgramFn,deleteProgram,"glDeleteProgram");
#undef LOAD
    vertex=createShader(MD3_GL_VERTEX_SHADER);fragment=createShader(MD3_GL_FRAGMENT_SHADER);
    shaderSource(vertex,1,&vertexSource,0);compileShader(vertex);
    getShaderiv(vertex,MD3_GL_COMPILE_STATUS,&status);if(!status) return 3;
    shaderSource(fragment,1,&fragmentSource,0);compileShader(fragment);
    getShaderiv(fragment,MD3_GL_COMPILE_STATUS,&status);if(!status) return 4;
    program=createProgram();attachShader(program,vertex);attachShader(program,fragment);
    bindAttrib(program,1,"oldPosition");linkProgram(program);
    getProgramiv(program,MD3_GL_LINK_STATUS,&status);if(!status) return 5;
    mq_glGenBuffers(2,buffers);
    mq_glBindBuffer(MQ_GL_ARRAY_BUFFER,buffers[0]);mq_glBufferData(MQ_GL_ARRAY_BUFFER,sizeof(fresh),fresh,MD3_GL_STATIC_DRAW);
    mq_glBindBuffer(MQ_GL_ARRAY_BUFFER,buffers[1]);mq_glBufferData(MQ_GL_ARRAY_BUFFER,sizeof(old),old,MD3_GL_STATIC_DRAW);
    mq_glBindBuffer(MQ_GL_ARRAY_BUFFER,0);
    playable_window_begin_frame(0,0,0);
    if(hardwareDrawWorld((const unsigned char *)&triangle,1,0,0,128,128,
            0,0,0,0,1,0,0,0,1,1,0,0,64,1)!=1) return 6;
    mq_glReadPixels(0,0,128,128,GL_BGRA_EXT,GL_UNSIGNED_BYTE,reference);
    playable_window_begin_frame(0,0,0);
    setupReferenceProjection();
    mq_glActiveTexture(MQ_GL_TEXTURE0);mq_glDisable(GL_TEXTURE_2D);
    mq_glActiveTexture(MQ_GL_TEXTURE1);mq_glDisable(GL_TEXTURE_2D);
    mq_glActiveTexture(MQ_GL_TEXTURE0);
    useProgram(program);
    uniform1f(getUniform(program,"backlerp"),0.5f);
    uniform3f(getUniform(program,"origin"),0,0,0);
    uniformMatrix(getUniform(program,"axes"),1,GL_FALSE,identity);
    mq_glColor4d(1,0,0,1);
    mq_glEnableClientState(GL_VERTEX_ARRAY);
    mq_glBindBuffer(MQ_GL_ARRAY_BUFFER,buffers[0]);
    mq_glVertexPointer(3,MD3_GL_SHORT,sizeof(packedVertex),(const GLvoid *)0);
    mq_glBindBuffer(MQ_GL_ARRAY_BUFFER,buffers[1]);
    attribPointer(1,3,MD3_GL_SHORT,GL_FALSE,sizeof(packedVertex),(const GLvoid *)0);
    enableAttrib(1);mq_glDrawArrays(GL_TRIANGLES,0,3);disableAttrib(1);
    useProgram(0);mq_glBindBuffer(MQ_GL_ARRAY_BUFFER,0);
    mq_glReadPixels(0,0,128,128,GL_BGRA_EXT,GL_UNSIGNED_BYTE,actual);
    if(mq_glGetError()!=GL_NO_ERROR || memcmp(reference,actual,sizeof(reference))) return 7;
    mq_glDeleteBuffers(2,buffers);deleteProgram(program);deleteShader(vertex);deleteShader(fragment);
    playable_window_shutdown();
    puts("PASS: packed MD3 frame interpolation and entity transform in GPU vertex shader match CPU framebuffer");
    return 0;
}
