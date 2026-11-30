#ifndef TG_MOD_H
#define TG_MOD_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct TgEngine TgEngine;

TgEngine *tg_init(const char *storage_dir);
void tg_free(TgEngine *engine);

char *tg_get_config_json(TgEngine *engine);
bool tg_set_config_json(TgEngine *engine, const char *config_json);

bool tg_record_message(
    TgEngine *engine,
    int64_t chat_id,
    int64_t message_id,
    const char *sender_name,
    bool is_outgoing,
    int64_t timestamp,
    const char *text,
    const char *media_kind,
    bool was_ttl
);

bool tg_record_edit(
    TgEngine *engine,
    int64_t chat_id,
    int64_t message_id,
    int64_t edit_date,
    const char *new_text
);

uint32_t tg_mark_deleted(
    TgEngine *engine,
    int64_t chat_id,
    const int64_t *message_ids,
    uint64_t count,
    int64_t deleted_at
);

char *tg_rescue_media_file(
    TgEngine *engine,
    int64_t chat_id,
    int64_t message_id,
    const char *src_path
);

char *tg_chat_archive_json(TgEngine *engine, int64_t chat_id);
char *tg_all_rescued_json(TgEngine *engine, uint32_t limit);
void tg_flush_archive(TgEngine *engine);
void tg_clear_archive(TgEngine *engine);
bool tg_verify_game_pin(TgEngine *engine, const char *pin);
bool tg_set_game_pin(TgEngine *engine, const char *pin);

void tg_free_str(char *ptr);

#ifdef __cplusplus
}
#endif

#endif /* TG_MOD_H */
