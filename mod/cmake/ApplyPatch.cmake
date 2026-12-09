# Applies PATCH_FILE to the git checkout in the current directory, once.
# FetchContent re-runs the patch step on reconfigure, so an already-applied patch is not an error.
execute_process(COMMAND git apply --check --ignore-whitespace "${PATCH_FILE}"
                RESULT_VARIABLE can_apply OUTPUT_QUIET ERROR_QUIET)
if(can_apply EQUAL 0)
    execute_process(COMMAND git apply --ignore-whitespace "${PATCH_FILE}" RESULT_VARIABLE applied)
    if(NOT applied EQUAL 0)
        message(FATAL_ERROR "Could not apply ${PATCH_FILE}")
    endif()
    return()
endif()
execute_process(COMMAND git apply --reverse --check --ignore-whitespace "${PATCH_FILE}"
                RESULT_VARIABLE already_applied OUTPUT_QUIET ERROR_QUIET)
if(NOT already_applied EQUAL 0)
    message(FATAL_ERROR "${PATCH_FILE} neither applies nor is already applied")
endif()
