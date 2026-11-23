import json
import os
import random
import time
import traceback
from dataclasses import dataclass
from typing import Any, Callable, Dict, Optional, Tuple

def log(level: str, msg: str, **fields: Any) -> None:
    rec = {"ts": int(time.time() * 1000), "level": level, "msg": msg, **fields}
    print(json.dumps(rec, ensure_ascii=False), flush=True)

@dataclass
class RetryPolicy:
    max_retries: int = 4
    base_ms: int = 150
    max_ms: int = 2500

def with_retry(fn: Callable[[], Any], policy: RetryPolicy, op: str, classify: Callable[[Exception], bool]) -> Any:
    attempt = 0
    while True:
        try:
            return fn()
        except Exception as e:
            retriable = classify(e)
            if attempt >= policy.max_retries or not retriable:
                log("error", "op_failed", op=op, attempt=attempt, err=str(e), tb=traceback.format_exc(limit=8))
                raise
            backoff = min(policy.max_ms, policy.base_ms * (2 ** attempt)) + random.randint(0, 50)
            log("warn", "op_retry", op=op, attempt=attempt, err=str(e), backoff_ms=backoff)
            time.sleep(backoff / 1000.0)
            attempt += 1
