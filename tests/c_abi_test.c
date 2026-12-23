#include "zargs.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(cond)                                                              \
    do {                                                                         \
        if (!(cond)) {                                                           \
            fprintf(stderr, "FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond);      \
            exit(1);                                                             \
        }                                                                        \
    } while (0)

static zargs_slice_t sl(const char *s) {
    zargs_slice_t r = { s, s ? strlen(s) : 0 };
    return r;
}

static zargs_slice_t sl_none(void) {
    zargs_slice_t r = { NULL, 0 };
    return r;
}

static zargs_slice_t sl_empty(void) {
    zargs_slice_t r = { "", 0 };
    return r;
}

static int str_eq(zargs_str_t s, const char *expected) {
    size_t elen = strlen(expected);
    if (s.ptr == NULL) return 0;
    if (s.len != elen) return 0;
    if (elen == 0) return 1;
    return memcmp(s.ptr, expected, elen) == 0;
}

static void test_meta_and_kebab(void) {
    CHECK(zargs_abi_version() == ZARGS_ABI_VERSION);
    CHECK(strcmp(zargs_version(), "0.4.0") == 0);

    zargs_str_t k1 = zargs_kebab("dryRun", 6);
    CHECK(str_eq(k1, "dry-run"));
    zargs_str_free(k1);

    zargs_str_t k2 = zargs_kebab("foo_bar", 7);
    CHECK(str_eq(k2, "foo-bar"));
    zargs_str_free(k2);

    /* Empty string & (NULL, 0) must return non-NULL sentinel */
    zargs_str_t ke = zargs_kebab(NULL, 0);
    CHECK(ke.ptr != NULL && ke.len == 0);
    zargs_str_free(ke);

    /* Freeing NULL is a safe no-op */
    zargs_str_t znull = { NULL, 0 };
    zargs_str_free(znull);
}

static void test_simple_tier(void) {
    /* Empty argv -> non-NULL sentinel (distinguished from OOM) */
    zargs_simple_result_t empty = zargs_simple_parse(NULL, 0, NULL, 0);
    CHECK(empty.items != NULL && empty.len == 0);
    zargs_simple_result_free(empty);

    zargs_simple_spec_t specs[2] = {
        { 'v', sl("verbose"), ZARGS_OPT_FLAG },
        { 'o', sl("output"), ZARGS_OPT_VALUE },
    };
    zargs_slice_t argv[6] = {
        sl("-v"), sl("-o"), sl("out.txt"), sl("--output="), sl("file.txt"), sl("--bogus")
    };

    zargs_simple_result_t res = zargs_simple_parse(argv, 6, specs, 2);
    CHECK(res.items != NULL && res.len == 5);

    CHECK(res.items[0].kind == ZARGS_TOK_FLAG);
    CHECK(res.items[0].short_opt == 'v');
    CHECK(str_eq(res.items[0].long_opt, "verbose"));
    CHECK(res.items[0].value.ptr == NULL);

    CHECK(res.items[1].kind == ZARGS_TOK_OPTION);
    CHECK(res.items[1].short_opt == 'o');
    CHECK(str_eq(res.items[1].value, "out.txt"));

    /* Explicit empty value `--output=` has non-NULL empty sentinel */
    CHECK(res.items[2].kind == ZARGS_TOK_OPTION);
    CHECK(res.items[2].value.ptr != NULL && res.items[2].value.len == 0);

    CHECK(res.items[3].kind == ZARGS_TOK_POSITIONAL);
    CHECK(str_eq(res.items[3].value, "file.txt"));

    CHECK(res.items[4].kind == ZARGS_TOK_UNKNOWN_OPTION);
    CHECK(str_eq(res.items[4].long_opt, "bogus"));
    zargs_simple_result_free(res);
}

static void test_builder_tier(void) {
    zargs_builder_spec_t specs[2] = {
        { sl("verbose"), ZARGS_OPT_FLAG, 'v', sl("verbose"), sl("Verbose output"), sl_none() },
        { sl("port"), ZARGS_OPT_VALUE, 'p', sl("port"), sl("Listen port"), sl("NUM") },
    };
    zargs_rule_t reqs[1] = { { sl("port"), sl("verbose") } };
    zargs_builder_config_t cfg = {
        sl("Usage: app [opts]"),
        false,
        specs, 2,
        reqs, 1,
        NULL, 0,
    };

    zargs_str_t usage = zargs_builder_usage(&cfg);
    CHECK(usage.ptr != NULL && usage.len > 0);
    CHECK(strstr(usage.ptr, "Usage: app [opts]") != NULL);
    zargs_str_free(usage);

    /* Success case */
    zargs_slice_t ok_argv[4] = { sl("-v"), sl("-p"), sl("8080"), sl("src.js") };
    zargs_builder_result_t r = zargs_builder_parse(&cfg, ok_argv, 4);
    CHECK(r.err_code == ZARGS_ERR_OK);
    CHECK(r.entries != NULL && r.entries_len == 2);
    CHECK(str_eq(r.entries[0].name, "verbose") && r.entries[0].flag_val == true);
    CHECK(str_eq(r.entries[1].name, "port") && r.entries[1].has_value && str_eq(r.entries[1].opt_val, "8080"));
    CHECK(r.positionals != NULL && r.positionals_len == 1);
    CHECK(str_eq(r.positionals[0], "src.js"));
    zargs_builder_result_free(r);

    /* Missing requirement violation */
    zargs_slice_t bad_argv[2] = { sl("-p"), sl("8080") };
    zargs_builder_result_t br = zargs_builder_parse(&cfg, bad_argv, 2);
    CHECK(br.err_code == ZARGS_ERR_MISSING_REQUIREMENT);
    CHECK(str_eq(br.diag.field, "port"));
    CHECK(str_eq(br.diag.related, "verbose"));
    zargs_builder_result_free(br);
}

static void test_schema_tier(void) {
    zargs_slice_t modes[2] = { sl("dev"), sl("prod") };
    zargs_schema_flag_t flags[4] = {
        {
            sl("port"), ZARGS_VAL_INT, 'p', sl_none(), sl("Port"), sl("PORT"),
            false, false, NULL, 0,
            { true, ZARGS_VAL_INT, false, 8080, 0.0, sl_none() },
        },
        {
            sl("color"), ZARGS_VAL_BOOLEAN, 0, sl_none(), sl("Color"), sl_none(),
            false, false, NULL, 0,
            { true, ZARGS_VAL_BOOLEAN, true, 0, 0.0, sl_none() },
        },
        {
            sl("mode"), ZARGS_VAL_ENUM, 'm', sl_none(), sl("Mode"), sl("MODE"),
            false, false, modes, 2,
            { true, ZARGS_VAL_ENUM, false, 0, 0.0, sl("dev") },
        },
        {
            sl("tag"), ZARGS_VAL_STRING, 't', sl_none(), sl("Tags"), sl("TAG"),
            false, true, NULL, 0,
            { false, 0, false, 0, 0.0, sl_none() },
        },
    };
    zargs_schema_positional_t pos[1] = {
        { sl("entry"), ZARGS_VAL_STRING, sl("Entry file"), true, false, NULL, 0, { false, 0, false, 0, 0.0, sl_none() } },
    };
    zargs_schema_t schema = {
        sl("Usage: app [options] <entry>"),
        false,
        flags, 4,
        pos, 1,
        NULL, 0,
        NULL, 0,
    };

    zargs_str_t usage = zargs_schema_usage(&schema);
    CHECK(usage.ptr != NULL && usage.len > 0);
    zargs_str_free(usage);

    zargs_slice_t argv[8] = {
        sl("--port"), sl("3000"), sl("--no-color"), sl("-m"), sl("prod"),
        sl("-t"), sl("a"), sl("index.js")
    };
    zargs_schema_result_t r = zargs_schema_parse(&schema, argv, 8);
    CHECK(r.err_code == ZARGS_ERR_OK);
    CHECK(r.values != NULL && r.values_len == 4);
    CHECK(str_eq(r.values[0].name, "port") && r.values[0].value.kind == ZARGS_VAL_INT && r.values[0].value.int_val == 3000);
    CHECK(str_eq(r.values[1].name, "color") && r.values[1].value.kind == ZARGS_VAL_BOOLEAN && r.values[1].value.bool_val == false);
    CHECK(str_eq(r.values[2].name, "mode") && r.values[2].value.kind == ZARGS_VAL_STRING && str_eq(r.values[2].value.str_val, "prod"));
    CHECK(str_eq(r.values[3].name, "tag") && r.values[3].value.kind == ZARGS_VAL_LIST && r.values[3].value.list_len == 1 && str_eq(r.values[3].value.list_items[0].str_val, "a"));
    CHECK(r.positionals != NULL && r.positionals_len == 1);
    CHECK(str_eq(r.positionals[0].name, "entry") && str_eq(r.positionals[0].value.str_val, "index.js"));
    /* Empty rest -> non-NULL sentinel */
    CHECK(r.rest != NULL && r.rest_len == 0);
    zargs_schema_result_free(r);

    /* Missing required positional */
    zargs_schema_result_t mr = zargs_schema_parse(&schema, NULL, 0);
    CHECK(mr.err_code == ZARGS_ERR_MISSING_REQUIRED_POSITIONAL);
    CHECK(str_eq(mr.diag.field, "entry"));
    zargs_schema_result_free(mr);

    /* Explicit empty long_opt vs NULL long_opt (auto kebab) */
    zargs_schema_flag_t f_empty_banner = {
        sl("dryRun"), ZARGS_VAL_BOOLEAN, 0, sl_none(), sl_empty(), sl_none(),
        false, false, NULL, 0,
        { false, 0, false, 0, 0.0, sl_none() },
    };
    zargs_schema_t s2 = { sl_empty(), false, &f_empty_banner, 1, NULL, 0, NULL, 0, NULL, 0 };
    zargs_slice_t dry_argv[1] = { sl("--dry-run") };
    zargs_schema_result_t r2 = zargs_schema_parse(&s2, dry_argv, 1);
    CHECK(r2.err_code == ZARGS_ERR_OK);
    CHECK(r2.values_len == 1 && r2.values[0].value.bool_val == true);
    zargs_schema_result_free(r2);
}

static void test_commands_tier(void) {
    zargs_command_t children[2] = {
        { sl("build"), sl("b"), sl("Build project"), NULL, 0, 1 },
        { sl("test"), sl("t"), sl("Run tests"), NULL, 0, 2 },
    };
    zargs_command_t root = { sl("cli"), sl_none(), sl("Root CLI"), children, 2, 0 };

    zargs_str_t usage = zargs_commands_usage(&root, sl("Usage: cli <command>"));
    CHECK(usage.ptr != NULL && strstr(usage.ptr, "build") != NULL);
    zargs_str_free(usage);

    zargs_slice_t argv[3] = { sl("b"), sl("--release"), sl("app.js") };
    zargs_command_resolved_t res = zargs_commands_resolve(&root, argv, 3);
    CHECK(res.err_code == ZARGS_ERR_OK);
    CHECK(str_eq(res.command_name, "build"));
    CHECK(res.user_data == 1);
    CHECK(res.path != NULL && res.path_len == 1 && str_eq(res.path[0], "build"));
    CHECK(res.remaining != NULL && res.remaining_len == 2);
    CHECK(str_eq(res.remaining[0], "--release"));
    CHECK(str_eq(res.remaining[1], "app.js"));
    zargs_commands_resolved_free(res);

    /* Empty argv -> root command, empty path & remaining non-NULL sentinels */
    zargs_command_resolved_t r0 = zargs_commands_resolve(&root, NULL, 0);
    CHECK(r0.err_code == ZARGS_ERR_OK);
    CHECK(str_eq(r0.command_name, "cli") && r0.user_data == 0);
    CHECK(r0.path != NULL && r0.path_len == 0);
    CHECK(r0.remaining != NULL && r0.remaining_len == 0);
    zargs_commands_resolved_free(r0);
}

int main(void) {
    test_meta_and_kebab();
    test_simple_tier();
    test_builder_tier();
    test_schema_tier();
    test_commands_tier();
    return 0;
}
