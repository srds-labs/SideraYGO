cmake_minimum_required(VERSION 3.24)
project(SideraYGO VERSION 0.1.0 LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
find_package(Qt6 6.8 REQUIRED COMPONENTS Quick QuickControls2 Sql Network)
qt_standard_project_setup(REQUIRES 6.8)
if(MSVC)
    add_compile_options(/utf-8 /W4)
endif()

qt_add_library(sidera_client_model STATIC
    src/resource_update.cpp src/resource_update.h
    src/app_identity.cpp src/app_identity.h
    src/card_catalog.cpp src/card_catalog.h
    src/deck_document.cpp src/deck_document.h
    src/player_files.cpp src/player_files.h
    src/replay_playback.cpp src/engine_service.cpp src/engine_service.h
    src/client_controller.cpp src/client_controller.h
    src/mycard_service.cpp src/mycard_service.h
    src/selection_session.h src/duel_protocol.h
    src/duel_session.cpp src/duel_session.h src/duel_state.cpp src/duel_state.h)
target_link_libraries(sidera_client_model PUBLIC Qt6::Core Qt6::Sql Qt6::Network PRIVATE archive_static)
target_compile_definitions(sidera_client_model PRIVATE LIBARCHIVE_STATIC)
if(WIN32)
    target_link_libraries(sidera_client_model PRIVATE Crypt32)
endif()
target_include_directories(sidera_client_model PUBLIC src)

qt_add_executable(SideraYGO src/main.cpp src/duel_audio.cpp src/duel_audio.h src/resource_startup.cpp src/resource_startup.h)
target_include_directories(SideraYGO PRIVATE ../miniaudio)
add_library(sidera_client_audio STATIC ../miniaudio/miniaudio.c)
target_link_libraries(SideraYGO PRIVATE sidera_client_audio sidera_client_model Qt6::Quick Qt6::QuickControls2)
qt_add_qml_module(SideraYGO
    URI Sidera.Client
    VERSION 1.0
    QML_FILES qml/Main.qml qml/ResourceStartup.qml qml/CardTile.qml qml/ZonePanel.qml qml/FieldRow.qml qml/DuelField.qml
    qml/ConnectionDialog.qml qml/MyCardDialog.qml qml/PracticeOpeningDialog.qml qml/DeckStorageBox.qml qml/ResponseDialog.qml qml/DuelInteraction.qml qml/CardStatus.qml qml/TimingControls.qml qml/DuelStatusPanel.qml qml/DuelAnimations.qml qml/FieldPrompt.qml qml/ControlIcon.qml
    qml/Theme.js qml/UiButton.qml qml/HomeActionButton.qml qml/DeckProjection.qml qml/DeckCaseButton.qml qml/DeckBoxPicker.qml qml/ChatPanel.qml qml/ChatMessage.qml qml/MetricBadge.qml qml/CardGeometry.js qml/CardPile.qml qml/AnimatedDialog.qml qml/FieldGrid.qml qml/CardActivity.qml qml/SelectionOutline.qml qml/HandGesture.qml qml/AccountAvatar.qml qml/AccountRating.qml qml/DeckEditorDialog.qml
    qml/DeckEditorGrid.qml qml/CardInformationPanel.qml qml/DeckLimitMarker.qml qml/ExtraDeckDialog.qml qml/ReplayLibrary.qml
    qml/AttackGlow.qml qml/DuelNumber.qml qml/ChainStrip.qml qml/Discharge.qml qml/NegationVeil.qml
    RESOURCES qml/art/rps-scissors.svg qml/art/rps-rock.svg qml/art/rps-paper.svg
    qml/art/mycard-icon.png qml/art/default-avatar.jpg qml/art/Oxanium.ttf qml/art/Oxanium-LICENSE.txt)
set_target_properties(SideraYGO PROPERTIES WIN32_EXECUTABLE TRUE)
if(WIN32)
    add_executable(SideraLauncher WIN32 windows/launcher.cpp)
    target_link_libraries(SideraLauncher PRIVATE user32)
    if(MSVC)
        set_property(TARGET SideraLauncher PROPERTY MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")
    endif()
    set(SIDERA_BINARY_NAME "SideraYGO")
    set(SIDERA_FILE_DESCRIPTION "Sidera YGO")
    configure_file(windows/version.rc.in client-version.rc @ONLY)
    target_sources(SideraYGO PRIVATE "${CMAKE_CURRENT_BINARY_DIR}/client-version.rc")
endif()

include(CTest)
if(BUILD_TESTING)
    find_package(Qt6 6.8 REQUIRED COMPONENTS Test QuickTest)
    qt_add_executable(sidera_resource_tests tests/resource_test.cpp)
    target_link_libraries(sidera_resource_tests PRIVATE sidera_client_model Qt6::Test archive_static)
    target_compile_definitions(sidera_resource_tests PRIVATE LIBARCHIVE_STATIC)
    add_test(NAME sidera_resources COMMAND sidera_resource_tests -o "${CMAKE_CURRENT_BINARY_DIR}/resource-test-results.txt,txt")
    # 相同 URI 的测试模块必须使用独立构建目录，避免覆盖正式模块生成的 qmldir/qrc。
    add_subdirectory(tests/startup)
    add_test(NAME sidera_resource_startup COMMAND sidera_resource_startup_tests -o "${CMAKE_CURRENT_BINARY_DIR}/resource-startup-test-results.txt,txt")
    set_tests_properties(sidera_resource_startup PROPERTIES TIMEOUT 30 ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_QPA_FONTDIR=$ENV{SystemRoot}/Fonts")
    qt_add_executable(sidera_client_mycard_tests tests/mycard_test.cpp)
    target_link_libraries(sidera_client_mycard_tests PRIVATE sidera_client_model Qt6::Test)
    add_test(NAME sidera_client_mycard COMMAND sidera_client_mycard_tests -o "${CMAKE_CURRENT_BINARY_DIR}/mycard-test-results.txt,txt")
    qt_add_executable(sidera_client_tests tests/model_test.cpp)
    target_link_libraries(sidera_client_tests PRIVATE sidera_client_model Qt6::Test)
    add_test(NAME sidera_client_model COMMAND sidera_client_tests -o "${CMAKE_CURRENT_BINARY_DIR}/model-test-results.txt,txt")
    qt_add_executable(sidera_client_network_tests tests/network_test.cpp)
    target_link_libraries(sidera_client_network_tests PRIVATE sidera_client_model Qt6::Test)
    add_test(NAME sidera_client_network COMMAND sidera_client_network_tests -o -,txt -o "${CMAKE_CURRENT_BINARY_DIR}/network-test-results.txt,txt")
    set_tests_properties(sidera_client_network PROPERTIES TIMEOUT 180)
    qt_add_executable(sidera_client_ui_tests tests/ui_test.cpp)
    target_link_libraries(sidera_client_ui_tests PRIVATE sidera_client_model Qt6::QuickTest Qt6::QuickControls2)
    target_compile_definitions(sidera_client_ui_tests PRIVATE QUICK_TEST_SOURCE_DIR="${CMAKE_CURRENT_SOURCE_DIR}/tests/qml")
    add_test(NAME sidera_client_ui COMMAND sidera_client_ui_tests -o -,txt -o "${CMAKE_CURRENT_BINARY_DIR}/ui-test-results.txt,txt")
    set_tests_properties(sidera_client_ui PROPERTIES TIMEOUT 300 ENVIRONMENT "QML_DISABLE_DISK_CACHE=1")
    add_test(NAME sidera_client_practice_ui COMMAND sidera_client_ui_tests -input "${CMAKE_CURRENT_SOURCE_DIR}/tests/practice-qml" -o "${CMAKE_CURRENT_BINARY_DIR}/practice-ui-test-results.txt,txt")
    set_tests_properties(sidera_client_practice_ui PROPERTIES TIMEOUT 180 ENVIRONMENT "QML_DISABLE_DISK_CACHE=1")
endif()
add_subdirectory(engine)
add_dependencies(SideraYGO SideraEngine)
if(BUILD_TESTING)
    qt_add_executable(sidera_client_engine_tests tests/engine_test.cpp ../gframe/replay.cpp)
    target_compile_definitions(sidera_client_engine_tests PRIVATE YGOPRO_HEADLESS NOMINMAX)
    target_include_directories(sidera_client_engine_tests PRIVATE ../sqlite3)
    target_link_libraries(sidera_client_engine_tests PRIVATE sidera_client_model sidera_engine_lzma Qt6::Test)
    add_dependencies(sidera_client_engine_tests SideraEngine)
    add_test(NAME sidera_client_engine COMMAND sidera_client_engine_tests -o "${CMAKE_CURRENT_BINARY_DIR}/engine-test-results.txt,txt")
    set_tests_properties(sidera_client_engine PROPERTIES TIMEOUT 300)
endif()
