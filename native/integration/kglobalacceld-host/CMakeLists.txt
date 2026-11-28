# SPDX-License-Identifier: GPL-3.0-or-later
# A minimal host for KDE's global shortcut service, for tests only. Since
# Plasma 6.x the service is a library that KWin loads; this program loads it
# on its own so that a private D-Bus session has org.kde.kglobalaccel.
cmake_minimum_required(VERSION 3.21)
project(KopypastKGlobalAccelDHost LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 17)
find_package(Qt6 REQUIRED COMPONENTS Core Gui DBus Widgets)
# Its package configuration does not look up the libraries it links to.
foreach(framework GlobalAccel Config CoreAddons Crash DBusAddons WindowSystem)
    find_package(KF6${framework} REQUIRED)
endforeach()
find_package(KGlobalAccelD REQUIRED)
add_executable(kglobalacceld-host main.cpp)
if(TARGET K::KGlobalAccelD)
    target_link_libraries(kglobalacceld-host PRIVATE K::KGlobalAccelD)
elseif(TARGET KGlobalAccelD::KGlobalAccelD)
    target_link_libraries(kglobalacceld-host PRIVATE KGlobalAccelD::KGlobalAccelD)
else()
    message(FATAL_ERROR "KGlobalAccelD exports no known library target")
endif()
target_link_libraries(kglobalacceld-host PRIVATE Qt6::Gui)
