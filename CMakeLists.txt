cmake_minimum_required(VERSION 3.28)

include(cmake/ReadVersion.cmake)

project(kubewatch VERSION ${VERSION_STRING})

# Export version to source code (used by UpdateChecker to compare against version.txt
# published on GitHub Pages)
configure_file(${CMAKE_SOURCE_DIR}/cmake/version.h.in ${CMAKE_SOURCE_DIR}/include/Version.h)

# Generate installer config/package XML from their .in templates
file(READ "${CMAKE_SOURCE_DIR}/installer/config/config.xml.in" _CONFIG_XML)
string(REPLACE "@VERSION_STRING@" "${VERSION_STRING}" _CONFIG_XML "${_CONFIG_XML}")
file(WRITE "${CMAKE_SOURCE_DIR}/installer/config/config.xml" "${_CONFIG_XML}")

string(TIMESTAMP _RELEASE_DATE "%Y-%m-%d")
file(READ "${CMAKE_SOURCE_DIR}/installer/packages/de.jensvogt.kubewatch/meta/package.xml.in" _PACKAGE_XML)
string(REPLACE "@VERSION_STRING@" "${VERSION_STRING}" _PACKAGE_XML "${_PACKAGE_XML}")
string(REPLACE "@RELEASE_DATE@" "${_RELEASE_DATE}" _PACKAGE_XML "${_PACKAGE_XML}")
file(WRITE "${CMAKE_SOURCE_DIR}/installer/packages/de.jensvogt.kubewatch/meta/package.xml" "${_PACKAGE_XML}")

set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_SCAN_FOR_MODULES OFF)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)

find_package(Qt6 COMPONENTS
        Core
        Gui
        Network
        Svg
        Qml
        Quick
        QuickControls2
        REQUIRED)

qt_standard_project_setup(REQUIRES 6.5)

# Keep the "/" QML resource prefix: main.cpp and the QML load qrc:/KubeWatch/... directly.
qt_policy(SET QTP0001 OLD)
qt_policy(SET QTP0004 NEW)

if (WIN32)
    set(APP_ICON_RESOURCE resources/kubewatch.rc)
endif ()

qt_add_executable(kubewatch
        main.cpp
        ${APP_ICON_RESOURCE}
        include/AppSettings.h
        src/AppSettings.cpp
        include/Version.h
        include/kubectl/KubeClient.h
        src/kubectl/KubeClient.cpp
        include/kubectl/KubectlClient.h
        src/kubectl/KubectlClient.cpp
        include/kubectl/KubeNetService.h
        src/kubectl/KubeNetService.cpp
        include/kubectl/KubeRows.h
        src/kubectl/KubeRows.cpp
        include/onelogin/OneLoginAuth.h
        src/onelogin/OneLoginAuth.cpp
        include/utils/Configuration.h
        src/utils/Configuration.cpp
        include/utils/DateTimeUtils.h
        include/utils/EventBus.h
        include/utils/JsonUtils.h
        include/utils/KubeFormat.h
        src/utils/KubeFormat.cpp
        include/utils/Logging.h
        include/utils/UpdateChecker.h
)

set_source_files_properties(
        qml/components/Nav.qml
        qml/components/TextMatch.qml
        qml/components/KubeFormat.qml
        qml/components/ResourceCatalog.qml
        PROPERTIES QT_QML_SINGLETON_TYPE TRUE)

qt_add_qml_module(kubewatch
        URI KubeWatch
        VERSION 1.0
        QML_FILES
        qml/Main.qml
        qml/LoginDialog.qml
        qml/components/AboutDialog.qml
        qml/components/Breadcrumb.qml
        qml/components/Card.qml
        qml/components/ClearButton.qml
        qml/components/DataTable.qml
        qml/components/DetailField.qml
        qml/components/EditResourceDialog.qml
        qml/components/FieldGrid.qml
        qml/components/FoldableTile.qml
        qml/components/KubeFormat.qml
        qml/components/LogPanel.qml
        qml/components/MessageDialog.qml
        qml/components/Nav.qml
        qml/components/NavButton.qml
        qml/components/ResourceCatalog.qml
        qml/components/ScaleDialog.qml
        qml/components/SectionHeader.qml
        qml/components/SideNav.qml
        qml/components/SimpleTable.qml
        qml/components/StatCard.qml
        qml/components/SubNavButton.qml
        qml/components/TextMatch.qml
        qml/components/ToggleSwitch.qml
        qml/pages/DaemonSetDetailsPage.qml
        qml/pages/DeploymentDetailsPage.qml
        qml/pages/GenericDetailsPage.qml
        qml/pages/IngressDetailsPage.qml
        qml/pages/CronJobDetailsPage.qml
        qml/pages/JobDetailsPage.qml
        qml/pages/LogsPage.qml
        qml/pages/NamespaceDetailsPage.qml
        qml/pages/NodeDetailsPage.qml
        qml/pages/OverviewPage.qml
        qml/pages/PodDetailsPage.qml
        qml/pages/ReplicaSetDetailsPage.qml
        qml/pages/ResourceListPage.qml
        qml/pages/ServiceDetailsPage.qml
        qml/pages/SettingsPage.qml
        RESOURCES
        resources/common/kubewatch.png
)

target_include_directories(kubewatch PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/include)
target_compile_definitions(kubewatch PRIVATE BUILD_DATE="${_RELEASE_DATE}")

target_link_libraries(kubewatch PRIVATE
        Qt6::Core
        Qt6::Gui
        Qt6::Network
        Qt6::Svg
        Qt6::Qml
        Qt6::Quick
        Qt6::QuickControls2
)

# qt_add_executable() does not set these itself: without WIN32_EXECUTABLE Windows opens a console
# window behind the app, and without MACOSX_BUNDLE macOS gets a bare binary instead of an .app.
set_target_properties(kubewatch PROPERTIES
        WIN32_EXECUTABLE TRUE
        MACOSX_BUNDLE TRUE
        MACOSX_BUNDLE_BUNDLE_NAME "KubeWatch"
        MACOSX_BUNDLE_GUI_IDENTIFIER "de.jensvogt.kubewatch"
        MACOSX_BUNDLE_BUNDLE_VERSION "${VERSION_STRING}"
        MACOSX_BUNDLE_SHORT_VERSION_STRING "${VERSION_STRING}")

# Development convenience on Windows: deploy the Qt runtime and the QML imports next to the
# build output, so the executable starts straight from the build directory. The release workflow
# and installer/build-installer.ps1 run windeployqt themselves into the installer data folder.
if (WIN32 AND NOT DEFINED CMAKE_TOOLCHAIN_FILE)
    find_program(WINDEPLOYQT_EXECUTABLE NAMES windeployqt6 windeployqt HINTS "${QT6_INSTALL_PREFIX}/bin" "${Qt6_DIR}/../../../bin")
    if (WINDEPLOYQT_EXECUTABLE)
        add_custom_command(TARGET kubewatch POST_BUILD
                COMMAND "${WINDEPLOYQT_EXECUTABLE}" --qmldir "${CMAKE_SOURCE_DIR}/qml" --no-translations
                        --no-compiler-runtime --no-system-d3d-compiler --no-opengl-sw "$<TARGET_FILE:kubewatch>"
                COMMENT "Deploying Qt runtime next to kubewatch.exe")
    endif ()
endif ()

if (UNIX AND NOT APPLE)
    # Packaged layout (deb/rpm) ships Qt's .so files in ../lib next to the binary; $ORIGIN/../lib
    # lets the binary find them without LD_LIBRARY_PATH. Additive to the build-tree RPATH, so local
    # builds still resolve Qt from the SDK used to configure them.
    set_target_properties(kubewatch PROPERTIES BUILD_RPATH "$ORIGIN/../lib")
endif ()
