cmake_minimum_required(VERSION 3.24)
project(a770_prototype LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_path(VULKAN_INCLUDE_DIR vulkan/vulkan.h HINTS "$ENV{VULKAN_SDK}/Include" REQUIRED)

add_executable(a770_probe src/a770_probe.cpp)
target_include_directories(a770_probe PRIVATE "${VULKAN_INCLUDE_DIR}")
target_compile_options(a770_probe PRIVATE /O2 /EHsc /utf-8 /W3)
