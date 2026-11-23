cmake_minimum_required(VERSION 3.16)
project(preprocessing C)

set(CMAKE_C_STANDARD 11)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

find_package(ICU 60.0 REQUIRED COMPONENTS uc i18n)

add_library(preprocessing SHARED
  tokenizer.t
  html_cleaner.t
  text_normalizer.t
  batch_pipeline.t
)

set_source_files_properties(tokenizer.t html_cleaner.t text_normalizer.t batch_pipeline.t PROPERTIES LANGUAGE C)

target_include_directories(preprocessing PRIVATE ${ICU_INCLUDE_DIRS})
target_link_libraries(preprocessing PRIVATE ${ICU_LIBRARIES})

set_target_properties(preprocessing PROPERTIES OUTPUT_NAME "preprocessing" PREFIX "lib" SUFFIX ".so")
