#include <windows.h>
#include <stdio.h>
#include <GL/gl.h>

__declspec(dllimport) int playable_window_gl_configure(const unsigned char *,int,int,int,int,int,int,int,int);
__declspec(dllimport) int playable_window_gl_configure_driver(const unsigned char *,int);
__declspec(dllimport) int playable_window_gl_configure_pixel_format(int,int,int,int);
__declspec(dllimport) int playable_window_gl_configure_display(int,int,int);
__declspec(dllimport) int playable_window_create(int,int);
__declspec(dllimport) int playable_window_gl_available(void);
__declspec(dllimport) int playable_window_gl_pixel_format(void);
__declspec(dllimport) int playable_window_gl_color_bits(void);
__declspec(dllimport) int playable_window_gl_depth_bits(void);
__declspec(dllimport) int playable_window_gl_stencil_bits(void);
__declspec(dllimport) int playable_window_gl_info(int,unsigned char *,int);
__declspec(dllimport) int playable_window_gl_has_extension(const unsigned char *,int);
__declspec(dllimport) int playable_window_gl_driver_fallback(void);
__declspec(dllimport) int playable_window_reset_video(void);
__declspec(dllimport) int playable_window_gl_set_swap_interval(int);
__declspec(dllimport) void playable_window_set_anisotropy(int);
__declspec(dllimport) void playable_window_set_allow_extensions(int);
__declspec(dllimport) void playable_window_set_texture_bits(int);
__declspec(dllimport) int playable_window_upload_texture_mipmapped(int,const unsigned char *,int,int,int);
__declspec(dllimport) void playable_window_begin_frame(int,int,int);
__declspec(dllimport) void playable_window_gl_end_frame(void);
__declspec(dllimport) int playable_window_presented_non_black(void);
__declspec(dllimport) void playable_window_gl_restore_gamma(void);
__declspec(dllimport) void playable_window_shutdown(void);

int main(void) {
    static const unsigned char driver[] = "opengl32.dll";
    static const unsigned char impossible[] = "GL_MINIQUAKE3_impossible_extension";
    static const unsigned char missingDriver[] = "mq3_missing_gl_driver.dll";
    static const unsigned char pixels[16] = {255,255,255,255,255,255,255,255,
                                            255,255,255,255,255,255,255,255};
    unsigned char text[4096];
    int selector;
    if (!playable_window_gl_configure(driver, 12, 24, 24, 8, 0, 0, 0, 0)) return 1;
    if (!playable_window_gl_configure_driver(driver, 12)) return 8;
    if (!playable_window_gl_configure_pixel_format(24, 24, 8, 0)) return 9;
    if (!playable_window_gl_configure_display(0, 0, 0)) return 10;
    if (!playable_window_create(320, 240)) return 2;
    if (!playable_window_gl_available() || playable_window_gl_pixel_format() < 1) return 3;
    if (playable_window_gl_color_bits() < 16 || playable_window_gl_depth_bits() < 15 ||
            playable_window_gl_stencil_bits() < 0) return 4;
    for (selector = 0; selector < 4; ++selector) {
        int length = playable_window_gl_info(selector, text, sizeof(text));
        if (length < 1 || length >= (int)sizeof(text) || text[length] != 0) return 5;
    }
    if (playable_window_gl_has_extension(impossible, (int)sizeof(impossible)-1)) return 6;
    if (!playable_window_gl_set_swap_interval(0)) return 7;
    playable_window_set_anisotropy(4);
    if (!playable_window_upload_texture_mipmapped(1, pixels, 2, 2, 1)) return 12;
    if (glGetError() != GL_NO_ERROR) return 13;
    playable_window_set_anisotropy(1);
    if (glGetError() != GL_NO_ERROR) return 14;
    playable_window_begin_frame(12,34,56);
    playable_window_gl_end_frame();
    if (playable_window_presented_non_black() != 320 * 240) return 11;
    if (!playable_window_reset_video()) return 15;
    playable_window_set_allow_extensions(0);
    if (!playable_window_gl_configure_driver(missingDriver, (int)sizeof(missingDriver)-1)) return 16;
    if (!playable_window_gl_configure_pixel_format(16, 16, 0, 0)) return 17;
    if (!playable_window_create(320, 240) || !playable_window_gl_available()) return 18;
    if (!playable_window_gl_driver_fallback()) return 19;
    playable_window_set_texture_bits(16);
    if (!playable_window_upload_texture_mipmapped(2, pixels, 2, 2, 1)) return 20;
    if (glGetError() != GL_NO_ERROR) return 21;
    playable_window_gl_restore_gamma();
    playable_window_shutdown();
    puts("playable window WGL lifecycle: PASS");
    return 0;
}
