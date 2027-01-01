# The nice_view shield sets up the panel, and this replaces only what is drawn on it.
if(CONFIG_SHIELD_NICE_VIEW)
  zephyr_library()
  zephyr_library_include_directories(${CMAKE_SOURCE_DIR}/include)
  zephyr_library_sources(screen.c pixel_operator_mono_16.c)
endif()
