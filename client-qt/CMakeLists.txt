cmake_minimum_required(VERSION 3.24)
project(SideraYGO VERSION 0.2.0 LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
find_package(Qt6 6.8 REQUIRED COMPONENTS Quick QuickControls2 Sql Network Concurrent)
qt_standard_project_setup(REQUIRES 6.8)
if(MSVC)
    add_compile_options(/utf-8 /W4)
endif()

qt_add_library(sidera_client_model STATIC
    src/window_display.cpp src/window_display.h
    src/resource_update.cpp src/resource_update.h
    src/mycard_library.cpp src/mycard_library.h
    src/replay_scripts.cpp src/replay_scripts.h
    src/app_identity.cpp src/app_identity.h
    src/card_picture_pack.cpp src/card_picture_pack.h
    src/card_display.cpp src/card_display.h
    src/card_catalog.cpp src/card_catalog.h src/card_order.h
    ../gframe/deck_share.cpp
    src/deck_document.cpp src/deck_document.h
    src/player_files.cpp src/player_files.h src/legacy_import.cpp src/legacy_import.h
    src/replay_setup.cpp src/replay_setup.h src/replay_index.cpp src/replay_index.h
    src/replay_events.cpp src/replay_events.h
    src/replay_playback.cpp src/replay_video.cpp src/replay_video.h src/engine_service.cpp src/engine_service.h
    src/client_controller.cpp src/client_controller.h src/room_bookmarks.cpp
    src/ladder.cpp src/ladder.h src/room_stream.cpp src/room_stream.h
    src/mycard_service.cpp src/mycard_service.h src/mycard_month.cpp src/mycard_month.h
    src/selection_session.h src/duel_protocol.h
    src/practice_probe.cpp src/practice_probe.h
    src/summon_preview.cpp
    src/synchro_preview.cpp
    src/duel_journal.cpp src/duel_journal.h src/player_effects.cpp src/restriction_events.cpp src/restrictions.cpp src/restrictions.h
    src/duel_session.cpp src/duel_session.h src/spectator_playback.cpp src/duel_reconnect.cpp src/duel_state.cpp src/duel_state.h)
target_link_libraries(sidera_client_model PUBLIC Qt6::Core Qt6::Sql Qt6::Network PRIVATE Qt6::CorePrivate Qt6::Concurrent Qt6::Gui archive_static libzstd_static sidera_engine_lzma)
target_compile_definitions(sidera_client_model PRIVATE LIBARCHIVE_STATIC)
if(WIN32)
    target_link_libraries(sidera_client_model PRIVATE Crypt32 winhttp)
endif()
target_include_directories(sidera_client_model PUBLIC src PRIVATE ../sqlite3)

qt_add_library(sidera_client_audio STATIC ../miniaudio/miniaudio.c src/duel_audio.cpp src/duel_audio.h)
target_include_directories(sidera_client_audio PRIVATE ../miniaudio)
target_link_libraries(sidera_client_audio PUBLIC Qt6::Core)
target_link_libraries(sidera_client_model PRIVATE sidera_client_audio)
qt_add_executable(SideraYGO src/main.cpp src/client_release.cpp src/client_release.h src/resource_startup.cpp src/resource_startup.h)
target_sources(SideraYGO PRIVATE src/replay_renderer.cpp src/mp4_writer.cpp src/mp4_writer.h)
if(WIN32)
    target_link_libraries(SideraYGO PRIVATE mfplat mfreadwrite mfuuid ole32)
    if(MSVC)
        # 缺少媒体功能的 Windows 仍能启动主程序。
        target_link_libraries(SideraYGO PRIVATE delayimp)
        target_link_options(SideraYGO PRIVATE /DELAYLOAD:mfplat.dll /DELAYLOAD:mfreadwrite.dll)
    endif()
endif()
target_link_libraries(SideraYGO PRIVATE sidera_client_model Qt6::Quick Qt6::QuickControls2 Qt6::Concurrent)
qt_add_qml_module(SideraYGO
    URI Sidera.Client
    VERSION 1.0
    QML_FILES qml/CardImage.qml qml/CardDisplaySettings.qml qml/PracticePanel.qml qml/PracticeHandPicker.qml qml/LegacyImportDialog.qml qml/ResourceNotice.qml qml/Main.qml qml/HomeTransition.qml qml/ResourceStartup.qml qml/CardTile.qml qml/ZonePanel.qml qml/FieldRow.qml qml/DuelField.qml
    qml/SpectatorBar.qml qml/Observatory.qml qml/StudyDesk.qml qml/MatBinding.qml qml/DuelWindow.qml qml/HomeLadder.qml qml/WatchList.qml qml/WatchEye.qml
    qml/RankingDialog.qml qml/RankingDeck.qml qml/RankingArt.qml
    qml/WindowSettings.qml qml/ClientUpdateProgress.qml qml/ReleaseNotes.qml
    qml/DeckReveal.qml qml/FrameWorkQueue.qml
    qml/StartupLogo.qml
    qml/ImpermanenceColumn.qml
    qml/HistoryEntry.qml qml/HistoryCard.qml qml/HistoryBranches.qml
    qml/DiceRoll.qml qml/OpeningDuel.qml qml/OpeningCard.qml qml/OpeningArt.js
    qml/ConnectionDialog.qml qml/RoomDirectory.qml qml/HomeRoomBar.qml qml/MyCardDialog.qml qml/MyCardMonth.qml qml/PracticeOpeningDialog.qml qml/DeckStorageBox.qml qml/DeckTitle.qml qml/ResponseDialog.qml qml/DuelInteraction.qml qml/CardStatus.qml qml/MaterialButton.qml qml/TimingControls.qml qml/DuelStatusPanel.qml qml/DuelAnimations.qml qml/AttackEffects.js qml/FieldPrompt.qml qml/ControlIcon.qml
    qml/Theme.js qml/AstralGlass.qml qml/UiButton.qml qml/ClientUpdateCheck.qml qml/IconAction.qml qml/NumberStepper.qml qml/HomeHeader.qml qml/HomeIcon.qml qml/HomeActionButton.qml qml/DeckProjection.qml qml/DeckCaseButton.qml qml/DeckBoxPicker.qml qml/ChatPanel.qml qml/ChatMessage.qml qml/MetricBadge.qml qml/CardGeometry.js qml/CardPile.qml qml/AnimatedDialog.qml qml/FieldGrid.qml qml/CardActivity.qml qml/CardRim.js qml/SelectionOutline.qml qml/AccountAvatar.qml qml/AccountRating.qml qml/DeckEditorDialog.qml
    qml/CardFace.qml qml/DeckThumbnail.qml
    qml/DeckQuickHints.qml qml/DeckAction.qml qml/DeckZoneBand.qml qml/DeckZoneIcon.qml qml/DeckDivider.qml qml/DeckGlow.qml
    qml/DeckEditorGrid.qml qml/DeckSearchFilters.qml qml/DeckLevelRange.qml qml/AttributeBadge.qml qml/AttributeArt.js qml/CardInformationPanel.qml qml/CardFacts.qml qml/CardSearchResult.qml qml/SeriesDialog.qml qml/CardReferenceDialog.qml qml/CardTypes.js qml/EffectText.js qml/ReviewedEffects.js qml/DeckLimitMarker.qml qml/DuelTray.qml qml/DuelHistory.qml qml/ReplayLibrary.qml qml/ReplaySaveDialog.qml qml/ReplayPanel.qml
    qml/AstralBackdrop.qml qml/CardBackPicker.qml qml/ImageCropDialog.qml qml/CroppedImage.qml qml/ImageCrop.js
    qml/StardustGlints.qml qml/DuelResultDialog.qml qml/HistoryList.qml qml/SearchInput.qml qml/PublicCardGrid.qml
    qml/DuelPromptGlass.qml qml/DuelPromptButton.qml qml/CounterPicker.qml qml/ActionBeam.qml qml/ResultFrame.qml qml/ResultHeading.qml
    qml/TurnSignal.qml qml/DuelActionLabel.qml qml/DuelRibbon.qml qml/DuelPromptFrame.qml qml/DockAccent.qml qml/DockFace.qml qml/WaitHeading.qml qml/AttackGlow.qml qml/DuelNumber.qml qml/ChainStrip.qml qml/ChainTrail.qml qml/Discharge.qml
    qml/SideraScrollBar.qml qml/EffectCanvas.qml qml/PlayerEffectTip.qml
    qml/GlassAction.qml qml/GlassInput.qml qml/OptionSwitch.qml qml/ConfirmationActions.qml
    qml/DeckTransferMenu.qml
    qml/PhaseAction.qml qml/PhaseAnnouncement.qml
    qml/ChainMarkers.qml qml/ChainBadge.qml qml/ChainAurora.qml qml/ChatEmotes.js qml/DuelClock.qml qml/FieldCountdown.qml
    RESOURCES
    qml/art/forbidden.svg qml/art/limited.svg qml/art/semi-limited.svg
    qml/art/emotes/laugh.png qml/art/emotes/ridiculous.png qml/art/emotes/stick_tongue.png qml/art/emotes/reluctant.png
    qml/art/emotes/sweat.png qml/art/emotes/confused.png qml/art/emotes/surprised.png qml/art/emotes/bawl.png
    qml/art/emotes/angry.png qml/art/emotes/rage.png qml/art/emotes/sneaky.png qml/art/emotes/obedient.png
    qml/art/emotes/good.png qml/art/emotes/cool.png qml/art/emotes/despise.png qml/art/emotes/shy.png
    qml/art/sidera.ico qml/art/stardust.png qml/art/stardust-violet.png
    qml/art/observatory/reading.webp qml/art/observatory/compass.webp
    qml/art/observatory/foil.webp qml/art/observatory/inscriptions.png
    qml/art/observatory/trays.png qml/art/observatory/front.png
    qml/art/observatory/rays.webp qml/art/observatory/gleam.webp
    qml/art/observatory/felt.webp qml/art/observatory/binding.webp
    qml/art/observatory/walnut.webp qml/art/observatory/wood.webp
    qml/art/observatory/rail.webp
    qml/art/observatory/bookmark0.webp qml/art/observatory/bookmark1.webp
    qml/art/observatory/bookmark2.webp qml/art/observatory/bookmark3.webp
    qml/art/deck-underlight.png
    qml/art/dice/blue-1.webp qml/art/dice/blue-2.webp qml/art/dice/blue-3.webp
    qml/art/dice/blue-4.webp qml/art/dice/blue-5.webp qml/art/dice/blue-6.webp
    qml/art/dice/red-1.webp qml/art/dice/red-2.webp qml/art/dice/red-3.webp
    qml/art/dice/red-4.webp qml/art/dice/red-5.webp qml/art/dice/red-6.webp
    qml/art/sidera-wordmark.png qml/art/sidera-startup.webp
    qml/art/astral.jpg qml/art/mycard-icon.png qml/art/default-avatar.jpg qml/art/Oxanium.ttf qml/art/Oxanium-LICENSE.txt)
set_target_properties(SideraYGO PROPERTIES WIN32_EXECUTABLE TRUE)
if(WIN32)
    configure_file(windows/icon.rc.in sidera-icon.rc @ONLY)
    add_executable(SideraLauncher WIN32 windows/launcher.cpp "${CMAKE_CURRENT_BINARY_DIR}/sidera-icon.rc")
    target_link_libraries(SideraLauncher PRIVATE user32)
    if(MSVC)
        set_property(TARGET SideraLauncher PROPERTY MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")
    endif()
    set(SIDERA_BINARY_NAME "SideraYGO")
    set(SIDERA_FILE_DESCRIPTION "Sidera YGO")
    configure_file(windows/version.rc.in client-version.rc @ONLY)
    target_sources(SideraYGO PRIVATE "${CMAKE_CURRENT_BINARY_DIR}/client-version.rc" "${CMAKE_CURRENT_BINARY_DIR}/sidera-icon.rc")
endif()

include(CTest)
if(BUILD_TESTING)
    # 首次构建前 CTest 还没有 command，标签可提前给定向构建提供目标名。
    function(sidera_test name target)
        add_test(NAME ${name} COMMAND ${target} ${ARGN})
        set_property(TEST ${name} APPEND PROPERTY LABELS "target:${target}")
    endfunction()
    find_package(Qt6 6.8 REQUIRED COMPONENTS Test QuickTest)
    qt_add_executable(sidera_resource_tests tests/resource_test.cpp)
    target_link_libraries(sidera_resource_tests PRIVATE sidera_client_model Qt6::Test archive_static)
    target_compile_definitions(sidera_resource_tests PRIVATE LIBARCHIVE_STATIC)
    sidera_test(sidera_resources sidera_resource_tests -o "${CMAKE_CURRENT_BINARY_DIR}/resource-test-results.txt,txt")
    # 相同 URI 的测试模块必须使用独立构建目录，避免覆盖正式模块生成的 qmldir/qrc。
    add_subdirectory(tests/startup)
    sidera_test(sidera_resource_startup sidera_resource_startup_tests -o "${CMAKE_CURRENT_BINARY_DIR}/resource-startup-test-results.txt,txt")
    set_tests_properties(sidera_resource_startup PROPERTIES TIMEOUT 30 ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_QPA_FONTDIR=$ENV{SystemRoot}/Fonts")
    qt_add_executable(sidera_client_mycard_tests tests/mycard_test.cpp)
    target_link_libraries(sidera_client_mycard_tests PRIVATE sidera_client_model Qt6::Test)
    sidera_test(sidera_client_mycard sidera_client_mycard_tests -o "${CMAKE_CURRENT_BINARY_DIR}/mycard-test-results.txt,txt")
    qt_add_executable(sidera_client_tests tests/model_test.cpp)
    target_link_libraries(sidera_client_tests PRIVATE sidera_client_model Qt6::Test Qt6::Gui)
    sidera_test(sidera_client_model sidera_client_tests -o "${CMAKE_CURRENT_BINARY_DIR}/model-test-results.txt,txt")
    qt_add_executable(sidera_client_network_tests tests/network_test.cpp)
    target_link_libraries(sidera_client_network_tests PRIVATE sidera_client_model Qt6::Test Qt6::Gui)
    sidera_test(sidera_client_network sidera_client_network_tests -o -,txt -o "${CMAKE_CURRENT_BINARY_DIR}/network-test-results.txt,txt")
    set_tests_properties(sidera_client_network PROPERTIES TIMEOUT 180)
    if(WIN32)
        add_executable(sidera_preview EXCLUDE_FROM_ALL tests/preview.cpp)
        target_link_libraries(sidera_preview PRIVATE sidera_client_model Qt6::Quick Qt6::QuickControls2)
        add_subdirectory(../tools/side-lab side-lab)
    endif()
    qt_add_executable(sidera_client_ui_tests tests/ui_test.cpp)
    add_dependencies(sidera_client_ui_tests SideraEngine)
    target_link_libraries(sidera_client_ui_tests PRIVATE sidera_client_model Qt6::QuickTest Qt6::QuickControls2)
    target_compile_definitions(sidera_client_ui_tests PRIVATE QUICK_TEST_SOURCE_DIR="${CMAKE_CURRENT_SOURCE_DIR}/tests/qml")
    sidera_test(sidera_client_ui sidera_client_ui_tests -o -,txt -o "${CMAKE_CURRENT_BINARY_DIR}/ui-test-results.txt,txt")
    # 整组覆盖数百个交互场景，带完整卡库的练习还需多次启动引擎。
    set_tests_properties(sidera_client_ui PROPERTIES COST 440 TIMEOUT 720 ENVIRONMENT "QML_DISABLE_DISK_CACHE=1")
    sidera_test(sidera_client_practice_ui sidera_client_ui_tests -input "${CMAKE_CURRENT_SOURCE_DIR}/tests/practice-qml" -o "${CMAKE_CURRENT_BINARY_DIR}/practice-ui-test-results.txt,txt")
    set_tests_properties(sidera_client_practice_ui PROPERTIES TIMEOUT 600 ENVIRONMENT "QML_DISABLE_DISK_CACHE=1")
    # 让跨局退出保护从没有草稿和待保存录像的独立会话开始。
    sidera_test(sidera_match_session_ui sidera_client_ui_tests -input "${CMAKE_CURRENT_SOURCE_DIR}/tests/match-qml")
    set_tests_properties(sidera_match_session_ui PROPERTIES TIMEOUT 60 ENVIRONMENT "QML_DISABLE_DISK_CACHE=1")
    # 翻牌用例打开真实引擎的动画计时，单独运行以免改变其他练习用例的默认时序。
    sidera_test(sidera_deck_reveal_ui sidera_client_ui_tests -input "${CMAKE_CURRENT_SOURCE_DIR}/tests/deck-reveal-qml" -o "${CMAKE_CURRENT_BINARY_DIR}/deck-reveal-ui-test-results.txt,txt")
    set_tests_properties(sidera_deck_reveal_ui PROPERTIES TIMEOUT 90 ENVIRONMENT "QML_DISABLE_DISK_CACHE=1")
    if(WIN32)
        set_property(TEST sidera_client_ui sidera_client_practice_ui sidera_match_session_ui sidera_deck_reveal_ui APPEND PROPERTY ENVIRONMENT "QT_QPA_FONTDIR=$ENV{SystemRoot}/Fonts")
    endif()
endif()
add_subdirectory(engine)
add_dependencies(SideraYGO SideraEngine)
if(BUILD_TESTING)
    qt_add_executable(sidera_client_engine_tests tests/engine_test.cpp ../gframe/replay.cpp)
    target_compile_definitions(sidera_client_engine_tests PRIVATE YGOPRO_HEADLESS NOMINMAX)
    target_include_directories(sidera_client_engine_tests PRIVATE ../sqlite3)
    target_link_libraries(sidera_client_engine_tests PRIVATE sidera_client_model sidera_engine_lzma Qt6::Test)
    add_dependencies(sidera_client_engine_tests SideraEngine SideraYGO)
    sidera_test(sidera_client_engine sidera_client_engine_tests -o "${CMAKE_CURRENT_BINARY_DIR}/engine-test-results.txt,txt")
    set_tests_properties(sidera_client_engine PROPERTIES TIMEOUT 300)
endif()
