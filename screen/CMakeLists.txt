# The nice_view shield sets up the panel, and this replaces only what is drawn on it.
if(CONFIG_SHIELD_NICE_VIEW)
  zephyr_library()
  zephyr_library_include_directories(${CMAKE_SOURCE_DIR}/include
    ${ZEPHYR_ZMK_SHIELD_NICE_VIEW_CUSTOM_MODULE_DIR}/boards/shields/nice_view_custom/widgets)
  zephyr_library_sources(screen.c pixel_operator_mono_16.c)
endif()
