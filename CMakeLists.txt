cmake_minimum_required(VERSION 3.24)
project(SideraYGO VERSION 0.1.0 LANGUAGES C CXX)
# 所有程序共用输出目录，客户端按同目录发现独立引擎。
set(CMAKE_RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}")
include(CTest)
include(cmake/ResourceDependencies.cmake)
add_subdirectory(client-qt)
