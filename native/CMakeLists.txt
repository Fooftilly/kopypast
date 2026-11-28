# SPDX-License-Identifier: GPL-3.0-or-later
cmake_minimum_required(VERSION 3.21)
# Keep in step with package/metadata.json; CI checks that they match.
project(KopypastFileIO VERSION 2.1.0 LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
find_package(Qt6 6.5 REQUIRED COMPONENTS Core Gui Qml)
# REQUIRES 6.5 turns on the Qt policies up to 6.5, such as QTP0001 (QML
# modules under :/qt/qml/), and keeps CMake from warning about them.
qt_standard_project_setup(REQUIRES 6.5)

# Opt-in AddressSanitizer and UndefinedBehaviorSanitizer build for tests.
# Never use it for packages: the module then needs the sanitizer runtimes.
option(KOPYPAST_SANITIZE "Build the module and its tests with ASan and UBSan" OFF)
if(KOPYPAST_SANITIZE)
    if(NOT CMAKE_CXX_COMPILER_ID MATCHES "GNU|Clang")
        message(FATAL_ERROR "KOPYPAST_SANITIZE needs GCC or Clang")
    endif()
    # Applies to every target below, which are all owned by this project.
    # Any finding stops the process, so CTest reports the test as failed.
    add_compile_options(-fsanitize=address,undefined -fno-sanitize-recover=all
        -fno-omit-frame-pointer -g -O1)
    add_link_options(-fsanitize=address,undefined)
    set(KOPYPAST_SANITIZER_ENV
        "ASAN_OPTIONS=detect_leaks=1:halt_on_error=1:strict_string_checks=1:detect_stack_use_after_return=1"
        "UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=1")
endif()
# The global shortcut type needs KDE's KGlobalAccel. AUTO builds it when the
# library is found; ON fails without it, which packages should use.
set(KOPYPAST_GLOBAL_SHORTCUT "AUTO" CACHE STRING "Build the GlobalShortcut type (AUTO, ON or OFF)")
set_property(CACHE KOPYPAST_GLOBAL_SHORTCUT PROPERTY STRINGS AUTO ON OFF)
set(kopypast_sources backupfile.h backupfile.cpp backuphistory.h backuphistory.cpp
    sharedlibrary.h sharedlibrary.cpp clipboard.h clipboard.cpp moduleinfo.h)
set(KOPYPAST_HAS_GLOBAL_SHORTCUT OFF)
if(KOPYPAST_GLOBAL_SHORTCUT STREQUAL "ON")
    find_package(KF6GlobalAccel 6.0 REQUIRED)
elseif(KOPYPAST_GLOBAL_SHORTCUT STREQUAL "AUTO")
    find_package(KF6GlobalAccel 6.0 QUIET)
elseif(NOT KOPYPAST_GLOBAL_SHORTCUT STREQUAL "OFF")
    message(FATAL_ERROR "KOPYPAST_GLOBAL_SHORTCUT must be AUTO, ON or OFF")
endif()
if(NOT KOPYPAST_GLOBAL_SHORTCUT STREQUAL "OFF" AND KF6GlobalAccel_FOUND)
    set(KOPYPAST_HAS_GLOBAL_SHORTCUT ON)
    list(APPEND kopypast_sources globalshortcut.h globalshortcut.cpp)
endif()
message(STATUS "Kopypast global shortcut (KGlobalAccel): ${KOPYPAST_HAS_GLOBAL_SHORTCUT}")

qt_add_library(kopypastfileio SHARED)
qt_add_qml_module(kopypastfileio
    URI io.github.fooftilly.kopypast.fileio
    VERSION 1.0
    OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/qml/io/github/fooftilly/kopypast/fileio"
    SOURCES ${kopypast_sources}
)
target_link_libraries(kopypastfileio PRIVATE Qt6::Core Qt6::Gui Qt6::Qml)
if(KOPYPAST_HAS_GLOBAL_SHORTCUT)
    target_link_libraries(kopypastfileio PRIVATE KF6::GlobalAccel)
endif()
target_compile_definitions(kopypastfileio PRIVATE KOPYPAST_VERSION="${PROJECT_VERSION}")

include(GNUInstallDirs)
set(KOPYPAST_QML_INSTALL_DIR "${CMAKE_INSTALL_LIBDIR}/qt6/qml" CACHE STRING "Qt QML module installation root")
set(module_dir "${KOPYPAST_QML_INSTALL_DIR}/io/github/fooftilly/kopypast/fileio")
set_target_properties(kopypastfileioplugin PROPERTIES INSTALL_RPATH "$ORIGIN")
install(TARGETS kopypastfileio kopypastfileioplugin LIBRARY DESTINATION "${module_dir}")
install(FILES
    "${CMAKE_BINARY_DIR}/qml/io/github/fooftilly/kopypast/fileio/qmldir"
    "${CMAKE_BINARY_DIR}/qml/io/github/fooftilly/kopypast/fileio/kopypastfileio.qmltypes"
    DESTINATION "${module_dir}")

# Removes exactly the files the last install wrote (build/install_manifest.txt).
if(NOT TARGET uninstall)
    configure_file("${CMAKE_CURRENT_SOURCE_DIR}/cmake/uninstall.cmake.in"
        "${CMAKE_CURRENT_BINARY_DIR}/uninstall.cmake" @ONLY)
    add_custom_target(uninstall COMMAND "${CMAKE_COMMAND}" -P "${CMAKE_CURRENT_BINARY_DIR}/uninstall.cmake")
endif()

include(CTest)
if(BUILD_TESTING)
    find_package(Qt6 REQUIRED COMPONENTS Test)
    qt_add_executable(tst_backupfile tst_backupfile.cpp)
    target_link_libraries(tst_backupfile PRIVATE kopypastfileio Qt6::Test Qt6::Qml)
    add_dependencies(tst_backupfile kopypastfileioplugin)
    qt_add_executable(tst_sharedlibrary tst_sharedlibrary.cpp)
    target_link_libraries(tst_sharedlibrary PRIVATE kopypastfileio Qt6::Test Qt6::Qml)
    add_dependencies(tst_sharedlibrary kopypastfileioplugin)
    add_test(NAME sharedlibrary COMMAND tst_sharedlibrary)
    set_tests_properties(sharedlibrary PROPERTIES
        ENVIRONMENT "KOPYPAST_TEST_QML_PATH=${CMAKE_BINARY_DIR}/qml")
    qt_add_executable(clipboard_peer clipboardpeer.cpp)
    target_link_libraries(clipboard_peer PRIVATE kopypastfileio Qt6::Gui)
    qt_add_executable(tst_clipboard tst_clipboard.cpp)
    target_link_libraries(tst_clipboard PRIVATE kopypastfileio Qt6::Gui Qt6::Test Qt6::Qml)
    add_dependencies(tst_clipboard kopypastfileioplugin)
    add_test(NAME clipboard COMMAND tst_clipboard)
    set_tests_properties(clipboard PROPERTIES
        ENVIRONMENT "QT_QPA_PLATFORM=offscreen;KOPYPAST_TEST_QML_PATH=${CMAKE_BINARY_DIR}/qml")
    qt_add_executable(tst_backuphistory tst_backuphistory.cpp)
    target_link_libraries(tst_backuphistory PRIVATE kopypastfileio Qt6::Test Qt6::Qml)
    add_dependencies(tst_backuphistory kopypastfileioplugin)
    add_test(NAME backuphistory COMMAND tst_backuphistory)
    set_tests_properties(backuphistory PROPERTIES
        ENVIRONMENT "KOPYPAST_TEST_QML_PATH=${CMAKE_BINARY_DIR}/qml")
    add_test(NAME backupfile COMMAND tst_backupfile)
    set_tests_properties(backupfile PROPERTIES
        ENVIRONMENT "KOPYPAST_TEST_QML_PATH=${CMAKE_BINARY_DIR}/qml;KOPYPAST_EXPECTED_VERSION=${PROJECT_VERSION}")
    set(kopypast_tests sharedlibrary clipboard backupfile backuphistory)
    if(KOPYPAST_HAS_GLOBAL_SHORTCUT)
        qt_add_executable(tst_globalshortcut tst_globalshortcut.cpp)
        target_link_libraries(tst_globalshortcut PRIVATE kopypastfileio KF6::GlobalAccel Qt6::Gui Qt6::Test Qt6::Qml)
        add_dependencies(tst_globalshortcut kopypastfileioplugin)
        add_test(NAME globalshortcut COMMAND tst_globalshortcut)
        # Without a daemon the test checks the type itself. With one on the
        # session bus, such as in CI, it also presses the key through it.
        set_tests_properties(globalshortcut PROPERTIES
            ENVIRONMENT "QT_QPA_PLATFORM=offscreen;KOPYPAST_TEST_QML_PATH=${CMAKE_BINARY_DIR}/qml")
        list(APPEND kopypast_tests globalshortcut)
    endif()
    if(KOPYPAST_SANITIZE)
        set_property(TEST ${kopypast_tests} APPEND PROPERTY
            ENVIRONMENT ${KOPYPAST_SANITIZER_ENV})
        # Known-bad programs outside the module: these tests pass only when
        # the sanitizers report the defect, proving the build is instrumented.
        foreach(fixture heap_overflow use_after_free signed_overflow)
            add_executable(sanitizer_${fixture} sanitizer-fixtures/${fixture}.cpp)
            add_test(NAME sanitizer_detects_${fixture} COMMAND sanitizer_${fixture})
            set_tests_properties(sanitizer_detects_${fixture} PROPERTIES
                ENVIRONMENT "${KOPYPAST_SANITIZER_ENV}")
        endforeach()
        # UBSan's object-size check would otherwise report this one first.
        target_compile_options(sanitizer_heap_overflow PRIVATE -fno-sanitize=undefined)
        set_tests_properties(sanitizer_detects_heap_overflow PROPERTIES
            PASS_REGULAR_EXPRESSION "AddressSanitizer: heap-buffer-overflow.*#[0-9]+ .*heap_overflow.cpp")
        set_tests_properties(sanitizer_detects_use_after_free PROPERTIES
            PASS_REGULAR_EXPRESSION "AddressSanitizer: heap-use-after-free.*#[0-9]+ .*use_after_free.cpp")
        set_tests_properties(sanitizer_detects_signed_overflow PROPERTIES
            PASS_REGULAR_EXPRESSION "signed_overflow.cpp:[0-9]+:[0-9]+: runtime error: signed integer overflow")
    endif()
endif()
