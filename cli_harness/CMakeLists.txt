find_package(Threads REQUIRED)

add_library(fm_batch STATIC
    batch_runner.cpp
)

target_include_directories(fm_batch PUBLIC
    ${CMAKE_CURRENT_SOURCE_DIR}
)

target_link_libraries(fm_batch PUBLIC
    fm_core
    Threads::Threads
)

set_target_properties(fm_batch PROPERTIES
    CXX_STANDARD 20
    CXX_STANDARD_REQUIRED ON
    CXX_EXTENSIONS OFF
)

target_compile_options(fm_batch PRIVATE
    $<$<CXX_COMPILER_ID:MSVC>:/W4 /WX /permissive- /utf-8 /Zc:__cplusplus>
    $<$<NOT:$<CXX_COMPILER_ID:MSVC>>:-Wall -Wextra -Wpedantic -Werror>
)

add_executable(fm_sim_cli
    main.cpp
)

target_link_libraries(fm_sim_cli PRIVATE
    fm_batch
)

set_target_properties(fm_sim_cli PROPERTIES
    CXX_STANDARD 20
    CXX_STANDARD_REQUIRED ON
    CXX_EXTENSIONS OFF
)

target_compile_options(fm_sim_cli PRIVATE
    $<$<CXX_COMPILER_ID:MSVC>:/W4 /WX /permissive- /utf-8 /Zc:__cplusplus>
    $<$<NOT:$<CXX_COMPILER_ID:MSVC>>:-Wall -Wextra -Wpedantic -Werror>
)
