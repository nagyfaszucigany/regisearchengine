#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <pthread.h>

typedef struct {
  char* text;
  char* links;
} clean_result_t;

clean_result_t html_clean(const char* html);
void html_clean_free(clean_result_t r);
char* normalize_nfkc_lower(const char* utf8);

typedef struct tokenizer_t tokenizer_t;
tokenizer_t* tokenizer_load(const char* vocab_path);
void tokenizer_free(tokenizer_t* tok);
size_t tokenizer_encode(const tokenizer_t* tok, const char* text, int32_t* out_ids, size_t max_ids);

typedef struct {
  const char* html;
  char* cleaned;
  int32_t* token_ids;
  size_t token_count;
} batch_item_t;

typedef struct {
  const batch_item_t* items;
  size_t n;
  size_t idx;
  pthread_mutex_t mu;
  tokenizer_t* tok;
} work_queue_t;

static void* worker(void* arg) {
  work_queue_t* q = (work_queue_t*)arg;
  for (;;) {
    pthread_mutex_lock(&q->mu);
    size_t i = q->idx++;
    pthread_mutex_unlock(&q->mu);
    if (i >= q->n) break;

    batch_item_t* it = (batch_item_t*)&q->items[i];
    clean_result_t cr = html_clean(it->html);
    char* norm = normalize_nfkc_lower(cr.text);
    html_clean_free(cr);

    it->cleaned = norm ? norm : strdup("");
    it->token_ids = (int32_t*)malloc(sizeof(int32_t) * 4096);
    it->token_count = tokenizer_encode(q->tok, it->cleaned, it->token_ids, 4096);
  }
  return NULL;
}

int batch_process_html(const char** html_docs, size_t n_docs, const char* vocab_path, batch_item_t** out_items) {
  if (!html_docs || n_docs == 0 || !vocab_path || !out_items) return -1;

  tokenizer_t* tok = tokenizer_load(vocab_path);
  if (!tok) return -2;

  batch_item_t* items = (batch_item_t*)calloc(n_docs, sizeof(batch_item_t));
  for (size_t i=0;i<n_docs;i++) items[i].html = html_docs[i];

  work_queue_t q = { .items = items, .n = n_docs, .idx = 0, .tok = tok };
  pthread_mutex_init(&q.mu, NULL);

  const size_t threads = (n_docs < 8) ? n_docs : 8;
  pthread_t* th = (pthread_t*)malloc(sizeof(pthread_t) * threads);
  for (size_t i=0;i<threads;i++) pthread_create(&th[i], NULL, worker, &q);
  for (size_t i=0;i<threads;i++) pthread_join(th[i], NULL);
  free(th);

  pthread_mutex_destroy(&q.mu);
  tokenizer_free(tok);

  *out_items = items;
  return 0;
}

void batch_items_free(batch_item_t* items, size_t n) {
  if (!items) return;
  for (size_t i=0;i<n;i++) {
    free(items[i].cleaned);
    free(items[i].token_ids);
  }
  free(items);
}
