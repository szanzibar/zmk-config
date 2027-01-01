#include <lvgl.h>
#include <zephyr/random/random.h>
#include <stdio.h>
#include <string.h>

#include <zmk/battery.h>
#include <zmk/display.h>
#include <zmk/event_manager.h>
#include <zmk/events/activity_state_changed.h>
#include <zmk/events/battery_state_changed.h>
#include <zmk/events/usb_conn_state_changed.h>
#include <zmk/usb.h>

#include "icons.h"
#include "pictures.h"

#define IS_LEFT IS_ENABLED(CONFIG_ZMK_SPLIT_ROLE_CENTRAL)

#if IS_LEFT
#include <zmk/ble.h>
#include <zmk/endpoints.h>
#include <zmk/events/ble_active_profile_changed.h>
#include <zmk/events/endpoint_changed.h>
#include <zmk/events/keycode_state_changed.h>
#include <zmk/events/layer_state_changed.h>
#include <zmk/hid.h>
#include <zmk/keymap.h>
#else
#include <zmk/events/split_peripheral_status_changed.h>
#include <zmk/split/bluetooth/peripheral.h>
#endif

LV_FONT_DECLARE(pixel_operator_mono_16);

/* The panel is mounted on its side, so we draw an upright page and rotate it. */
#define WIDTH 68
#define HEIGHT 160
#define FORMAT LV_COLOR_FORMAT_L8

struct state {
    const struct icon *signal;
    uint8_t battery;
    bool powered;
    uint8_t picture;
#if IS_LEFT
    uint8_t profile;
    uint8_t layer;
    zmk_mod_flags_t mods;
#endif
};

static struct state shown;
static uint8_t picture;
static lv_obj_t *page;
static lv_obj_t *panel;
static uint8_t page_buf[LV_CANVAS_BUF_SIZE(WIDTH, HEIGHT, 8, LV_DRAW_BUF_STRIDE_ALIGN)];
static uint8_t panel_buf[LV_CANVAS_BUF_SIZE(HEIGHT, WIDTH, 8, LV_DRAW_BUF_STRIDE_ALIGN)];

static const struct icon *read_signal(void) {
#if IS_LEFT
    if (zmk_endpoint_get_selected().transport == ZMK_TRANSPORT_USB) {
        return &icon_usb;
    }
    if (zmk_ble_active_profile_is_open()) {
        return &icon_bt_unbonded;
    }
    return zmk_ble_active_profile_is_connected() ? &icon_bt : &icon_bt_no_signal;
#else
    return zmk_split_bt_peripheral_is_connected() ? &icon_bt : &icon_bt_no_signal;
#endif
}

static void draw_text(lv_layer_t *layer, int x, int y, int width, lv_text_align_t align,
                      const char *text) {
    lv_draw_label_dsc_t label;
    lv_draw_label_dsc_init(&label);
    label.font = &pixel_operator_mono_16;
    label.color = lv_color_black();
    label.align = align;
    label.text = text;
    lv_draw_label(layer, &label, &(lv_area_t){x, y, x + width - 1, y + 15});
}

/* lv_canvas_set_px would triple the cost of a redraw. */
static void set_px(int x, int y, bool black) {
    page_buf[y * LV_DRAW_BUF_STRIDE(WIDTH, FORMAT) + x] = black ? 0x00 : 0xff;
}

static void draw_icon(int x, int y, const struct icon *icon, bool inverted) {
    int stride = DIV_ROUND_UP(icon->width, 8);

    for (int row = 0; row < icon->height; row++) {
        for (int col = 0; col < icon->width; col++) {
            bool black = icon->bits[row * stride + col / 8] & BIT(7 - col % 8);
            set_px(x + col, y + row, black != inverted);
        }
    }
}

static void draw_picture(int y, int height, const uint8_t *picture) {
    for (int row = 0; row < height; row++) {
        int from_right = PICTURE_HEIGHT - 1 - row;
        for (int col = 0; col < WIDTH; col++) {
            set_px(col, y + row,
                   picture[PICTURE_PALETTE + col * PICTURE_STRIDE + from_right / 8] &
                       BIT(7 - from_right % 8));
        }
    }
}

static void fill_black(int x, int y, int width, int height) {
    for (int row = y; row < y + height; row++) {
        for (int col = x; col < x + width; col++) {
            set_px(col, row, true);
        }
    }
}

static void draw(const struct state *state) {
    char battery[5];
    snprintf(battery, sizeof(battery), state->powered ? "%u" : "%u%%", state->battery);

    lv_canvas_fill_bg(page, lv_color_white(), LV_OPA_COVER);

    lv_layer_t layer;
    lv_canvas_init_layer(page, &layer);
    draw_text(&layer, 1, 1, 40, LV_TEXT_ALIGN_LEFT, battery);
#if IS_LEFT
    draw_text(&layer, 0, 120, WIDTH, LV_TEXT_ALIGN_CENTER, zmk_keymap_layer_name(state->layer));
#endif
    lv_canvas_finish_layer(page, &layer);

    fill_black(43, 0, 24, 15);
    draw_icon(43 + (24 - state->signal->width) / 2, (15 - state->signal->height) / 2,
              state->signal, false);
    if (state->powered) {
        draw_icon(4 + strlen(battery) * 8, 3, &icon_bolt, false);
    }

    draw_picture(20, IS_LEFT ? 98 : PICTURE_HEIGHT, pictures[state->picture]);

#if IS_LEFT
    static const struct {
        const struct icon *icon;
        zmk_mod_flags_t flags;
    } mods[] = {
        {&icon_control, MOD_LCTL | MOD_RCTL},
        {&icon_shift, MOD_LSFT | MOD_RSFT},
        {&icon_option, MOD_LALT | MOD_RALT},
        {&icon_command, MOD_LGUI | MOD_RGUI},
    };
    for (int i = 0; i < ARRAY_SIZE(mods); i++) {
        draw_icon(2 + i * 16, 138, mods[i].icon, state->mods & mods[i].flags);
    }

    draw_icon(18, 155, &icon_profiles, false);
    fill_black(18 + state->profile * 7, 155, 3, 3);
#endif

    lv_draw_sw_rotate(page_buf, panel_buf, WIDTH, HEIGHT,
                      lv_draw_buf_width_to_stride(WIDTH, FORMAT),
                      lv_draw_buf_width_to_stride(HEIGHT, FORMAT), LV_DISPLAY_ROTATION_270, FORMAT);
    lv_obj_invalidate(panel);
}

static void refresh(struct k_work *work) {
    struct state now;
    memset(&now, 0, sizeof(now));
    now.signal = read_signal();
    now.battery = zmk_battery_state_of_charge();
#if IS_ENABLED(CONFIG_USB_DEVICE_STACK)
    now.powered = zmk_usb_is_powered();
#endif
    now.picture = picture;
#if IS_LEFT
    now.profile = zmk_ble_active_profile_index();
    now.layer = zmk_keymap_layer_index_to_id(zmk_keymap_highest_layer_active());
    now.mods = zmk_hid_get_explicit_mods();
#endif

    /* A redraw costs far more than a key press, and most key presses change nothing here. */
    if (memcmp(&now, &shown, sizeof(now)) != 0) {
        shown = now;
        draw(&now);
        /* ZMK's redraw timer is off while idle. */
        lv_refr_now(NULL);
    }
}

static K_WORK_DEFINE(refresh_work, refresh);

/* Other listeners may still be handling this event, so the state is read once the work runs. */
static int on_event(const zmk_event_t *event) {
    const struct zmk_activity_state_changed *activity = as_zmk_activity_state_changed(event);
    if (activity && activity->state == ZMK_ACTIVITY_ACTIVE) {
        picture = (picture + 1 + sys_rand32_get() % (ARRAY_SIZE(pictures) - 1)) %
                  ARRAY_SIZE(pictures);
    }
    if (zmk_display_is_initialized()) {
        k_work_submit_to_queue(zmk_display_work_q(), &refresh_work);
    }
    return ZMK_EV_EVENT_BUBBLE;
}

ZMK_LISTENER(screen, on_event);
ZMK_SUBSCRIPTION(screen, zmk_activity_state_changed);
ZMK_SUBSCRIPTION(screen, zmk_battery_state_changed);
#if IS_ENABLED(CONFIG_USB_DEVICE_STACK)
ZMK_SUBSCRIPTION(screen, zmk_usb_conn_state_changed);
#endif
#if IS_LEFT
ZMK_SUBSCRIPTION(screen, zmk_ble_active_profile_changed);
ZMK_SUBSCRIPTION(screen, zmk_endpoint_changed);
ZMK_SUBSCRIPTION(screen, zmk_keycode_state_changed);
ZMK_SUBSCRIPTION(screen, zmk_layer_state_changed);
#else
ZMK_SUBSCRIPTION(screen, zmk_split_peripheral_status_changed);
#endif

static lv_obj_t *create_canvas(lv_obj_t *parent, void *buf, int width, int height) {
    lv_obj_t *canvas = lv_canvas_create(parent);
    lv_canvas_set_buffer(canvas, buf, width, height, FORMAT);
    return canvas;
}

lv_obj_t *zmk_display_status_screen(void) {
    picture = sys_rand32_get() % ARRAY_SIZE(pictures);
    lv_obj_t *screen = lv_obj_create(NULL);
    page = create_canvas(screen, page_buf, WIDTH, HEIGHT);
    lv_obj_add_flag(page, LV_OBJ_FLAG_HIDDEN);
    panel = create_canvas(screen, panel_buf, HEIGHT, WIDTH);
    k_work_submit_to_queue(zmk_display_work_q(), &refresh_work);
    return screen;
}
