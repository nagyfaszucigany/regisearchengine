\l .j.q

queries:([]
  time:`timestamp$();
  query_hash:`symbol$();
  model:`symbol$();
  latency:`float$();
  tokens:`int$();
  cache_hit:`boolean$();
  user_id:`symbol$()
 )

crawler:([]
  time:`timestamp$();
  domain:`symbol$();
  response_time:`float$();
  status_code:`int$();
  content_length:`long$();
  worker_id:`int$()
 )

gpu:([]
  time:`timestamp$();
  gpu_id:`int$();
  temperature:`float$();
  memory_used:`long$();
  memory_total:`long$();
  utilization:`float$();
  power_draw:`float$()
 )

.u.upd:{[t;d]
  @[value t;();,;d];
  :`ok
 }

.ingest:{[raw]
  lines:raze {x where 0<count each x} enlist "\n" vs raw;
  if[0=count lines; :`ok];
  parsed:.j.k each lines;
  typ:`$ each {x[`type] except `query} each parsed;
  $[all typ=`query;
      {[p]
        rows:flip `time`query_hash`model`latency`tokens`cache_hit`user_id!(
          `timestamp$ {`timestamp$ x[`time] except .z.p} each p;
          `symbol$ {`$ string x[`query_hash] except ""} each p;
          `symbol$ {`$ string x[`model] except ""} each p;
          `float$ {x[`latency] except 0f} each p;
          `int$ {x[`tokens] except 0i} each p;
          `boolean$ {x[`cache_hit] except 0b} each p;
          `symbol$ {`$ string x[`user_id] except ""} each p
        );
        .u.upd[`queries;rows]
      }[parsed];
      all typ=`crawler;
      {[p]
        rows:flip `time`domain`response_time`status_code`content_length`worker_id!(
          `timestamp$ {`timestamp$ x[`time] except .z.p} each p;
          `symbol$ {`$ string x[`domain] except ""} each p;
          `float$ {x[`response_time] except 0f} each p;
          `int$ {x[`status_code] except 0i} each p;
          `long$ {x[`content_length] except 0} each p;
          `int$ {x[`worker_id] except 0i} each p
        );
        .u.upd[`crawler;rows]
      }[parsed];
      all typ=`gpu;
      {[p]
        rows:flip `time`gpu_id`temperature`memory_used`memory_total`utilization`power_draw!(
          `timestamp$ {`timestamp$ x[`time] except .z.p} each p;
          `int$ {x[`gpu_id] except 0i} each p;
          `float$ {x[`temperature] except 0f} each p;
          `long$ {x[`memory_used] except 0} each p;
          `long$ {x[`memory_total] except 0} each p;
          `float$ {x[`utilization] except 0f} each p;
          `float$ {x[`power_draw] except 0f} each p
        );
        .u.upd[`gpu;rows]
      }[parsed];
      :`ok]
 }

.z.ts:{:0N}