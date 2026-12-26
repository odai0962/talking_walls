cmake_minimum_required(VERSION 3.18)
project(wallvision CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CORE ${CMAKE_CURRENT_SOURCE_DIR}/../../../../../native)

add_library(wallvision SHARED
  wallvision_jni.cpp ${CORE}/wallvision/wallvision.cpp
  statue_jni.cpp ${CORE}/statue/statue.cpp)
target_include_directories(wallvision PRIVATE ${CORE}/wallvision ${CORE}/statue)
# السرعة مهمة هون حتى بنسخة التجربة. NaN لازم تضل محسوبة صح، فبلا -ffast-math كاملة.
target_compile_options(wallvision PRIVATE -O3 -fno-math-errno -funsafe-math-optimizations -fvisibility=hidden)
