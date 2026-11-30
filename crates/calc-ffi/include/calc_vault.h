#ifndef CALC_VAULT_H
#define CALC_VAULT_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct CvEngine CvEngine;

CvEngine *cv_init(const char *storage_dir);
void cv_free(CvEngine *engine);
char *cv_copy_last_error(CvEngine *engine);

char *cv_calc_press(CvEngine *engine, const char *key);
char *cv_calc_snapshot(CvEngine *engine);

bool cv_vault_is_unlocked(CvEngine *engine);
void cv_vault_lock(CvEngine *engine);
bool cv_vault_unlock(CvEngine *engine, const char *pin);

char *cv_vault_list_json(CvEngine *engine);
char *cv_vault_settings_json(CvEngine *engine);

/* media_type: 0 = Photo, 1 = Video */
char *cv_vault_import_file(
    CvEngine *engine,
    const char *src_path,
    const char *thumb_path,
    uint8_t media_type,
    const char *mime,
    const char *original_name,
    uint32_t width,
    uint32_t height,
    uint64_t duration_ms,
    const char *album_id
);

uint8_t *cv_vault_read_blob(
    CvEngine *engine,
    const char *item_id,
    bool prefer_thumb,
    uint64_t *out_len
);

bool cv_vault_export_file(CvEngine *engine, const char *item_id, const char *dest_path);
bool cv_vault_delete_item(CvEngine *engine, const char *item_id);

char *cv_vault_create_album(CvEngine *engine, const char *name);
bool cv_vault_delete_album(CvEngine *engine, const char *album_id);
bool cv_vault_move_item(CvEngine *engine, const char *item_id, const char *album_id);
/* returns 1 if favorited, 0 if unfavorited, -1 on error */
int32_t cv_vault_toggle_favorite(CvEngine *engine, const char *item_id);

char *cv_vault_get_stream_url(CvEngine *engine, const char *item_id);
bool cv_vault_change_pin(CvEngine *engine, const char *old_pin, const char *new_pin);
/* mode: 0 = Immediate, 1 = OnEquals */
bool cv_vault_set_trigger_mode(CvEngine *engine, uint8_t mode);

void cv_free_str(char *ptr);
void cv_free_bytes(uint8_t *ptr, uint64_t len);

#ifdef __cplusplus
}
#endif

#endif /* CALC_VAULT_H */
