"""Shared fixtures: the bridge loaded as a module, and every Pecron product's
TSL from fixtures/products.json run through the same steps as `setup`."""
import importlib.machinery
import importlib.util
import io
import json
import os
import sys
import urllib.request

import pytest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FIXTURES = os.path.join(ROOT, "tests", "fixtures")
VENDOR = os.path.join(ROOT, "vendor", "pecron_monitor")

# The F3000LFP these tests know most about: the station the plugin was
# built against, the only one tried live.
F3000LFP = "p11wPr"


def load_bridge():
    loader = importlib.machinery.SourceFileLoader("pecron_bridge", os.path.join(ROOT, "pecron-bridge"))
    spec = importlib.util.spec_from_loader("pecron_bridge", loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


bridge = load_bridge()
if VENDOR not in sys.path:
    sys.path.insert(0, VENDOR)
import cloud_api
import constants

# For the tests, which import it from here once the vendored folder is on the path.
import monitor_data  # noqa: F401

with open(os.path.join(FIXTURES, "products.json"), encoding="utf-8") as handle:
    PRODUCTS = json.load(handle)


class Response(io.BytesIO):
    def __enter__(self):
        return self

    def __exit__(self, *exc):
        return False


def product_tsl(product_key):
    """(controls, properties) for a product as `setup` gets them: the
    vendored get_product_tsl and the bridge's product_properties, both
    answered from the fixture instead of the cloud, then with_option_names."""
    body = json.dumps({"code": 200, "data": {"properties": PRODUCTS[product_key]["properties"]}}).encode()
    original = urllib.request.urlopen
    urllib.request.urlopen = lambda *args, **kwargs: Response(body)
    try:
        region = constants.REGIONS["eu"]
        controls = cloud_api.get_product_tsl("token", region, product_key)
        properties = bridge.product_properties("token", region, product_key)
    finally:
        urllib.request.urlopen = original
    return bridge.with_option_names(controls, properties), properties


@pytest.fixture(params=sorted(PRODUCTS), ids=lambda pk: f"{PRODUCTS[pk]['name']}-{pk}")
def product(request):
    """Each product as (key, name, controls, properties)."""
    controls, properties = product_tsl(request.param)
    return request.param, PRODUCTS[request.param]["name"], controls, properties


def sample(data_type):
    return {"BOOL": True, "INT": 10, "FLOAT": 10.0, "DOUBLE": 10.0, "ENUM": 0, "TEXT": "x"}.get(data_type, 0)


def synthetic_reading(properties):
    """A reading with every property the TSL lists, each sub-field 10, every
    switch on, and no fault."""
    kv = {}
    for prop in properties:
        code, data_type = prop["code"], prop.get("dataType")
        if code == bridge.FAULT_CODE:
            continue
        if data_type == "STRUCT" and isinstance(prop.get("specs"), list):
            kv[code] = {field["code"]: sample(field.get("dataType")) for field in prop["specs"]}
        elif data_type == "ARRAY":
            kv[code] = []
        else:
            kv[code] = sample(data_type)
    return kv


def station(controls, **device):
    """A Station with no transports: enough to read and to check settings."""
    return bridge.Station({"name": "F3000LFP", "tsl_cache": controls, **device}, None)
