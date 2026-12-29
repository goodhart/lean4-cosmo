/* Entry point of the combined Lean executable: bin/{lean,lake,leanir,leanchecker,leanexport} are links
   to one file, which picks the tool from the name it was started under. */
#include <string.h>

extern "C" {
int lean_main(int argc, char ** argv);
void lean_finalize_for_exit_with_code(int code);
int lake_tool_main(int argc, char ** argv);
int leanir_tool_main(int argc, char ** argv);
int leanchecker_tool_main(int argc, char ** argv);
int leanexport_tool_main(int argc, char ** argv);
extern bool lean_cosmo_lake_visible;
}

static bool is_tool(char const * arg0, char const * tool) {
    char const * b = strrchr(arg0, '/');
    b = b ? b + 1 : arg0;
    size_t n = strlen(tool);
    return strncmp(b, tool, n) == 0 && (b[n] == 0 || b[n] == '.');
}

int main(int argc, char ** argv) {
    char const * a = argc > 0 ? argv[0] : "lean";
    if (is_tool(a, "lake")) { lean_cosmo_lake_visible = true; return lake_tool_main(argc, argv); }
    if (is_tool(a, "leanir")) return leanir_tool_main(argc, argv);
    if (is_tool(a, "leanchecker")) { lean_cosmo_lake_visible = true; return leanchecker_tool_main(argc, argv); }
    if (is_tool(a, "leanexport")) return leanexport_tool_main(argc, argv);
    int rc = lean_main(argc, argv);
    lean_finalize_for_exit_with_code(rc);
    return rc;
}
