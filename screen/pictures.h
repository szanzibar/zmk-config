/* Art by Hammerbeam, fetched from GPeye/hammerbeam-slideshow and not copied here, since only GPeye
 * has Hammerbeam's consent to publish it. */

#pragma once

#include <lvgl.h>

/* art.c describes its images in LVGL 8's format, which LVGL 9 can't compile. */
struct lvgl8_image {
    struct {
        int cf, always_zero, reserved, w, h;
    } header;
    int data_size;
    const uint8_t *data;
};
#undef lv_img_dsc_t
#define lv_img_dsc_t struct lvgl8_image
#define LV_IMG_CF_INDEXED_1BIT 0
#include <art.c>

/* Lying on their side, after an 8 byte palette. A set bit is black. */
#define PICTURE_HEIGHT 140
#define PICTURE_PALETTE 8
#define PICTURE_STRIDE 18

/* 18, 20 and 22 show people, and the left half would cut off the subject of 23. */
static const uint8_t *const pictures[] = {
    hammerbeam1_map,  hammerbeam2_map,  hammerbeam3_map,  hammerbeam4_map,  hammerbeam5_map,
    hammerbeam6_map,  hammerbeam7_map,  hammerbeam8_map,  hammerbeam9_map,  hammerbeam10_map,
    hammerbeam11_map, hammerbeam12_map, hammerbeam13_map, hammerbeam14_map, hammerbeam15_map,
    hammerbeam16_map, hammerbeam17_map, hammerbeam19_map, hammerbeam21_map, hammerbeam24_map,
    hammerbeam25_map, hammerbeam26_map, hammerbeam27_map, hammerbeam28_map, hammerbeam29_map,
    hammerbeam30_map,
};
