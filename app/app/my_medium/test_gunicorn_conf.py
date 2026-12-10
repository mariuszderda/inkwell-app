import runpy
from pathlib import Path

import pytest

CONF = runpy.run_path(str(Path(__file__).with_name("gunicorn.conf.py")))


@pytest.mark.parametrize(
    ("forwarded_for", "expected"),
    [
        ("203.0.113.7", "203.0.113.7"),
        ("198.51.100.1, 203.0.113.7", "203.0.113.7"),  # pierwszy wpis podrobiony
        ("2001:db8::1", "2001:db8::1"),
        ("", "10.42.0.1"),  # sonda Kubernetesa
        ("evil - - [x]", "10.42.0.1"),
    ],
)
def test_log_address(forwarded_for, expected):
    assert CONF["log_address"](forwarded_for, "10.42.0.1") == expected
