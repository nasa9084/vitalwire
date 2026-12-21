# Prints the protobuf bytes that Core/Tests/VitalCoreTests/OTLPEncoderTests.swift expects, using the official
# opentelemetry-proto: python3 -m venv venv && venv/bin/pip install opentelemetry-proto==1.46.2 && venv/bin/python tools/golden_bytes.py
from opentelemetry.proto.collector.metrics.v1 import metrics_service_pb2 as svc
from opentelemetry.proto.metrics.v1 import metrics_pb2 as m
from opentelemetry.proto.common.v1 import common_pb2 as c

def kv(k, v):
    a = c.AnyValue()
    if isinstance(v, bool): a.bool_value = v
    elif isinstance(v, int): a.int_value = v
    elif isinstance(v, float): a.double_value = v
    else: a.string_value = v
    return c.KeyValue(key=k, value=a)

def full():
    r = svc.ExportMetricsServiceRequest()
    rm = r.resource_metrics.add()
    rm.resource.attributes.extend([kv("service.name","apple-health"), kv("user","alice"), kv("replica",3), kv("debug",False), kv("ratio",0.5)])
    sm = rm.scope_metrics.add()
    sm.scope.name = "tech.web-apps.vitalwire"; sm.scope.version = "1.0 (1)"
    g = sm.metrics.add(); g.name="health.heart_rate"; g.description="Heart rate"; g.unit="{beat}/min"
    p = g.gauge.data_points.add(); p.time_unix_nano = 1766300000*10**9; p.as_double = 62.0; p.attributes.extend([kv("health.source","Apple Watch")])
    p = g.gauge.data_points.add(); p.time_unix_nano = 1766300060*10**9 + 500000000; p.as_double = 0.0
    s = sm.metrics.add(); s.name="health.steps"; s.unit="{step}"
    s.sum.aggregation_temporality = m.AGGREGATION_TEMPORALITY_CUMULATIVE; s.sum.is_monotonic = True
    p = s.sum.data_points.add(); p.start_time_unix_nano = 1766242800*10**9; p.time_unix_nano = 1766300000*10**9; p.as_double = 1234.0
    return r

def empty():
    r = svc.ExportMetricsServiceRequest()
    rm = r.resource_metrics.add()
    rm.resource.attributes.extend([kv("service.name","apple-health")])
    sm = rm.scope_metrics.add(); sm.scope.name = "s"
    return r

for name, r in [("full", full()), ("noMetrics", empty())]:
    print(name, r.SerializeToString().hex())
