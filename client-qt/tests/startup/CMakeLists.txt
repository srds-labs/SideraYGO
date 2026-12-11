qt_add_executable(sidera_resource_startup_tests
    ../resource_startup_test.cpp ../../src/resource_startup.cpp ../../src/resource_startup.h)
target_link_libraries(sidera_resource_startup_tests PRIVATE
    sidera_client_model Qt6::Quick Qt6::QuickControls2 Qt6::Test)
set_source_files_properties(../../qml/ResourceStartup.qml PROPERTIES QT_RESOURCE_ALIAS ResourceStartup.qml)
qt_add_qml_module(sidera_resource_startup_tests URI Sidera.Client VERSION 1.0
    OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/Sidera/Client"
    QML_FILES ../../qml/ResourceStartup.qml)
