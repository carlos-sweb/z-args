/* z-args C-ABI v1 — Host-agnostic command-line argument parsing library.
 *
 * Tiers exposed:
 *   - Tier 1 (Simple):   zargs_simple_parse()
 *   - Tier 2 (Builder):  zargs_builder_parse(), zargs_builder_usage()
 *   - Tier 3 (Schema):   zargs_schema_parse(), zargs_schema_usage()
 *   - Tier 4 (Commands): zargs_commands_resolve(), zargs_commands_usage()
 *   - Helpers:           zargs_abi_version(), zargs_version(), zargs_kebab()
 *
 * Memory & sentinel contract:
 *   - Input strings use `zargs_slice_t`:
 *       * Required strings: `(NULL, 0)` is treated safely as `""`.
 *       * Optional strings: `ptr == NULL` means absent/default;
 *         `ptr != NULL && len == 0` means explicit empty string `""`.
 *   - Output owned strings use `zargs_str_t`:
 *       * Empty valid string: non-NULL static sentinel with `len == 0`.
 *       * Allocation failure (OOM): `ptr == NULL && len == 0`.
 *       * Always release with `zargs_str_free()` (safe on NULL/sentinel).
 *   - Output arrays use non-NULL static sentinels when empty and valid
 *     (`err_code == ZARGS_ERR_OK`), so `items == NULL && len == 0` on
 *     unwrapped list returns (`zargs_simple_result_t`) unambiguously means OOM.
 *     Always release results with their matching `zargs_*_free()` function.
 */
#ifndef ZARGS_H
#define ZARGS_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define ZARGS_ABI_VERSION 1u

/* Error codes */
#define ZARGS_ERR_OK                          0u
#define ZARGS_ERR_OUT_OF_MEMORY               1u
#define ZARGS_ERR_INVALID_SCHEMA              2u
#define ZARGS_ERR_UNKNOWN_OPTION              3u
#define ZARGS_ERR_MISSING_VALUE               4u
#define ZARGS_ERR_UNEXPECTED_VALUE            5u
#define ZARGS_ERR_INVALID_VALUE               6u
#define ZARGS_ERR_MISSING_REQUIRED_FLAG       7u
#define ZARGS_ERR_MISSING_REQUIRED_POSITIONAL 8u
#define ZARGS_ERR_TOO_MANY_POSITIONALS        9u
#define ZARGS_ERR_MISSING_REQUIREMENT         10u
#define ZARGS_ERR_CONFLICTING_OPTIONS         11u
#define ZARGS_ERR_INVALID_ARGUMENT            12u

/* Option kinds (Simple & Builder) */
#define ZARGS_OPT_FLAG  0u
#define ZARGS_OPT_VALUE 1u

/* Simple token kinds */
#define ZARGS_TOK_FLAG             0u
#define ZARGS_TOK_OPTION           1u
#define ZARGS_TOK_POSITIONAL       2u
#define ZARGS_TOK_UNKNOWN_OPTION   3u
#define ZARGS_TOK_MISSING_VALUE    4u
#define ZARGS_TOK_UNEXPECTED_VALUE 5u

/* Schema value types & ParsedValue kinds */
#define ZARGS_VAL_BOOLEAN 0u
#define ZARGS_VAL_STRING  1u
#define ZARGS_VAL_INT     2u
#define ZARGS_VAL_FLOAT   3u
#define ZARGS_VAL_ENUM    4u
#define ZARGS_VAL_LIST    5u

typedef struct zargs_slice_t {
    const char *ptr;
    size_t len;
} zargs_slice_t;

typedef struct zargs_str_t {
    const char *ptr;
    size_t len;
} zargs_str_t;

typedef struct zargs_diag_t {
    uint32_t err_code;
    uint8_t short_opt; /* 0 = none */
    zargs_str_t long_opt;
    zargs_str_t field;
    zargs_str_t raw;
    zargs_str_t related;
} zargs_diag_t;

typedef struct zargs_rule_t {
    zargs_slice_t a;
    zargs_slice_t b;
} zargs_rule_t;

/* ==========================================================================
 * Metadata & utility
 * ========================================================================== */

uint32_t zargs_abi_version(void);
const char *zargs_version(void);
void zargs_str_free(zargs_str_t s);
void zargs_diag_free(zargs_diag_t *diag);
zargs_str_t zargs_kebab(const char *s, size_t len);

/* ==========================================================================
 * Tier 1: Simple
 * ========================================================================== */

typedef struct zargs_simple_spec_t {
    uint8_t short_opt;      /* 0 = none */
    zargs_slice_t long_opt; /* ptr == NULL = none */
    uint8_t kind;           /* ZARGS_OPT_FLAG or ZARGS_OPT_VALUE */
} zargs_simple_spec_t;

typedef struct zargs_simple_token_t {
    uint8_t kind;         /* ZARGS_TOK_* */
    uint8_t short_opt;    /* 0 = none */
    zargs_str_t long_opt; /* ptr == NULL = none */
    zargs_str_t value;    /* ptr == NULL = none; non-NULL + len 0 = "" */
} zargs_simple_token_t;

typedef struct zargs_simple_result_t {
    zargs_simple_token_t *items; /* NULL + len 0 = OOM; non-NULL + len 0 = empty */
    size_t len;
} zargs_simple_result_t;

zargs_simple_result_t zargs_simple_parse(
    const zargs_slice_t *argv,
    size_t argc,
    const zargs_simple_spec_t *specs,
    size_t spec_count
);
void zargs_simple_result_free(zargs_simple_result_t res);

/* ==========================================================================
 * Tier 2: Builder
 * ========================================================================== */

typedef struct zargs_builder_spec_t {
    zargs_slice_t name;
    uint8_t kind;             /* ZARGS_OPT_FLAG or ZARGS_OPT_VALUE */
    uint8_t short_opt;        /* 0 = none */
    zargs_slice_t long_opt;   /* ptr == NULL = none */
    zargs_slice_t help;       /* ptr == NULL = "" */
    zargs_slice_t value_name; /* ptr == NULL = "VALUE" */
} zargs_builder_spec_t;

typedef struct zargs_builder_config_t {
    zargs_slice_t banner;
    bool stop_at_positional;
    const zargs_builder_spec_t *specs;
    size_t spec_count;
    const zargs_rule_t *requires;
    size_t requires_count;
    const zargs_rule_t *conflicts;
    size_t conflicts_count;
} zargs_builder_config_t;

typedef struct zargs_builder_entry_t {
    zargs_str_t name;
    uint8_t kind; /* ZARGS_OPT_FLAG or ZARGS_OPT_VALUE */
    bool flag_val;
    bool has_value;
    zargs_str_t opt_val;
} zargs_builder_entry_t;

typedef struct zargs_builder_result_t {
    zargs_builder_entry_t *entries;
    size_t entries_len;
    zargs_str_t *positionals;
    size_t positionals_len;
    uint32_t err_code;
    zargs_diag_t diag;
} zargs_builder_result_t;

zargs_builder_result_t zargs_builder_parse(
    const zargs_builder_config_t *cfg,
    const zargs_slice_t *argv,
    size_t argc
);
void zargs_builder_result_free(zargs_builder_result_t res);
zargs_str_t zargs_builder_usage(const zargs_builder_config_t *cfg);

/* ==========================================================================
 * Tier 3: Schema
 * ========================================================================== */

typedef struct zargs_default_t {
    bool has_default;
    uint8_t kind; /* ZARGS_VAL_BOOLEAN / STRING / INT / FLOAT / ENUM */
    bool bool_val;
    int64_t int_val;
    double float_val;
    zargs_slice_t str_val;
} zargs_default_t;

typedef struct zargs_schema_flag_t {
    zargs_slice_t name;
    uint8_t value_type;       /* ZARGS_VAL_BOOLEAN / STRING / INT / FLOAT / ENUM */
    uint8_t short_opt;        /* 0 = none */
    zargs_slice_t long_opt;   /* ptr == NULL = auto kebab-case from name */
    zargs_slice_t help;       /* ptr == NULL = "" */
    zargs_slice_t value_name; /* ptr == NULL = "VALUE" */
    bool required;
    bool multiple;
    const zargs_slice_t *choices;
    size_t choices_len;
    zargs_default_t default_val;
} zargs_schema_flag_t;

typedef struct zargs_schema_positional_t {
    zargs_slice_t name;
    uint8_t value_type; /* ZARGS_VAL_BOOLEAN / STRING / INT / FLOAT / ENUM */
    zargs_slice_t help; /* ptr == NULL = "" */
    bool required;
    bool rest;
    const zargs_slice_t *choices;
    size_t choices_len;
    zargs_default_t default_val;
} zargs_schema_positional_t;

typedef struct zargs_schema_t {
    zargs_slice_t banner;
    bool stop_at_positional;
    const zargs_schema_flag_t *flags;
    size_t flags_len;
    const zargs_schema_positional_t *positionals;
    size_t positionals_len;
    const zargs_rule_t *requires;
    size_t requires_len;
    const zargs_rule_t *conflicts;
    size_t conflicts_len;
} zargs_schema_t;

typedef struct zargs_parsed_val_t {
    uint8_t kind; /* ZARGS_VAL_BOOLEAN / STRING / INT / FLOAT / LIST */
    bool bool_val;
    int64_t int_val;
    double float_val;
    zargs_str_t str_val;
    struct zargs_parsed_val_t *list_items;
    size_t list_len;
} zargs_parsed_val_t;

typedef struct zargs_named_val_t {
    zargs_str_t name;
    zargs_parsed_val_t value;
} zargs_named_val_t;

typedef struct zargs_schema_result_t {
    zargs_named_val_t *values;
    size_t values_len;
    zargs_named_val_t *positionals;
    size_t positionals_len;
    zargs_str_t *rest;
    size_t rest_len;
    zargs_str_t *raw_positionals;
    size_t raw_positionals_len;
    uint32_t err_code;
    zargs_diag_t diag;
} zargs_schema_result_t;

zargs_schema_result_t zargs_schema_parse(
    const zargs_schema_t *schema,
    const zargs_slice_t *argv,
    size_t argc
);
void zargs_schema_result_free(zargs_schema_result_t res);
zargs_str_t zargs_schema_usage(const zargs_schema_t *schema);

/* ==========================================================================
 * Tier 4: Commands
 * ========================================================================== */

typedef struct zargs_command_t {
    zargs_slice_t name;
    zargs_slice_t alias; /* ptr == NULL = none */
    zargs_slice_t help;  /* ptr == NULL = "" */
    const struct zargs_command_t *children;
    size_t children_len;
    size_t user_data;
} zargs_command_t;

typedef struct zargs_command_resolved_t {
    zargs_str_t command_name;
    size_t user_data;
    zargs_str_t *path;
    size_t path_len;
    zargs_str_t *remaining;
    size_t remaining_len;
    uint32_t err_code;
} zargs_command_resolved_t;

zargs_command_resolved_t zargs_commands_resolve(
    const zargs_command_t *root,
    const zargs_slice_t *argv,
    size_t argc
);
void zargs_commands_resolved_free(zargs_command_resolved_t res);
zargs_str_t zargs_commands_usage(const zargs_command_t *cmd, zargs_slice_t banner);

#ifdef __cplusplus
}
#endif

#endif /* ZARGS_H */
