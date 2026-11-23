#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>

// HTML cleaner:
// - strips tags
// - decodes a core set of HTML entities
// - extracts href/src links into a newline-separated list
// This is designed for crawler throughput, so it uses a single-pass state machine.

static int is_tag_char(char c) {
  return (c>='a'&&c<='z')||(c>='A'&&c<='Z')||(c>='0'&&c<='9')||c=='/'||c=='!'||c=='-'||c==':';
}

static const char* decode_entity(const char* s, size_t n, char* out, size_t* out_len) {
  // Supports: &amp; &lt; &gt; &quot; &#39; &nbsp;
  if (n >= 5 && strncmp(s, "&amp;", 5)==0) { out[0]='&'; *out_len=1; return s+5; }
  if (n >= 4 && strncmp(s, "&lt;", 4)==0) { out[0]='<'; *out_len=1; return s+4; }
  if (n >= 4 && strncmp(s, "&gt;", 4)==0) { out[0]='>'; *out_len=1; return s+4; }
  if (n >= 6 && strncmp(s, "&quot;", 6)==0) { out[0]='"'; *out_len=1; return s+6; }
  if (n >= 5 && strncmp(s, "&#39;", 5)==0) { out[0]='\''; *out_len=1; return s+5; }
  if (n >= 6 && strncmp(s, "&nbsp;", 6)==0) { out[0]=' '; *out_len=1; return s+6; }
  out[0]='&'; *out_len=1; return s+1;
}

typedef struct {
  char* text;
  char* links;
} clean_result_t;

static void append_char(char** buf, size_t* len, size_t* cap, char c) {
  if (*len + 2 >= *cap) {
    *cap = (*cap==0) ? 1024 : (*cap*2);
    *buf = (char*)realloc(*buf, *cap);
  }
  (*buf)[(*len)++] = c;
  (*buf)[*len] = 0;
}

static void append_str(char** buf, size_t* len, size_t* cap, const char* s, size_t n) {
  for (size_t i=0;i<n;i++) append_char(buf, len, cap, s[i]);
}

static void extract_url_attr(const char* p, const char* end, char** links, size_t* llen, size_t* lcap) {
  // expects p at first quote of attribute value
  if (p >= end) return;
  char quote = *p;
  if (quote != '"' && quote != '\'') return;
  p++;
  const char* q = p;
  while (q < end && *q != quote) q++;
  if (q <= p) return;
  append_str(links, llen, lcap, p, (size_t)(q-p));
  append_char(links, llen, lcap, '\n');
}

clean_result_t html_clean(const char* html) {
  clean_result_t r = {0};
  size_t tlen=0,tcap=0,llen=0,lcap=0;

  const char* p = html;
  const size_t n = strlen(html);

  enum { TEXT, TAG, SCRIPT, STYLE } state = TEXT;
  int tag_depth = 0;

  for (size_t i=0;i<n;i++) {
    char c = p[i];
    if (state == TEXT) {
      if (c == '<') { state = TAG; tag_depth=1; continue; }
      if (c == '&') {
        char outc[8]; size_t outn=0;
        const char* np = decode_entity(p+i, n-i, outc, &outn);
        append_str(&r.text, &tlen, &tcap, outc, outn);
        i += (size_t)(np - (p+i)) - 1;
        continue;
      }
      append_char(&r.text, &tlen, &tcap, c);
    } else if (state == TAG) {
      if (c == '<') { tag_depth++; continue; }
      if (c == '>') {
        tag_depth--;
        if (tag_depth <= 0) state = TEXT;
        continue;
      }
      // crude tag-name detection to skip script/style bodies
      if ((c=='s' || c=='S') && i+5<n && (strncasecmp(p+i, "script", 6)==0)) { state = SCRIPT; }
      if ((c=='s' || c=='S') && i+4<n && (strncasecmp(p+i, "style", 5)==0)) { state = STYLE; }

      // link extraction for href/src
      if ((c=='h' || c=='H') && i+3<n && (strncasecmp(p+i, "href", 4)==0)) {
        const char* q = p+i+4;
        while (q < p+n && (*q==' '||*q=='\t'||*q=='\n'||*q=='\r'||*q=='=')) q++;
        extract_url_attr(q, p+n, &r.links, &llen, &lcap);
      }
      if ((c=='s' || c=='S') && i+2<n && (strncasecmp(p+i, "src", 3)==0)) {
        const char* q = p+i+3;
        while (q < p+n && (*q==' '||*q=='\t'||*q=='\n'||*q=='\r'||*q=='=')) q++;
        extract_url_attr(q, p+n, &r.links, &llen, &lcap);
      }
    } else if (state == SCRIPT) {
      if (c=='<' && i+8<n && strncasecmp(p+i, "</script>", 9)==0) { state = TAG; tag_depth=1; }
    } else if (state == STYLE) {
      if (c=='<' && i+7<n && strncasecmp(p+i, "</style>", 8)==0) { state = TAG; tag_depth=1; }
    }
  }

  if (!r.text) r.text = strdup("");
  if (!r.links) r.links = strdup("");
  return r;
}

void html_clean_free(clean_result_t r) {
  free(r.text);
  free(r.links);
}
