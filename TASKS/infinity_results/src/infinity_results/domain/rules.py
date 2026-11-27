"""Pure Python clinical formatting, critical flags, and date/time parsing rules."""

from __future__ import annotations

import re
from datetime import date, datetime, time, timedelta
from decimal import Decimal, InvalidOperation, ROUND_HALF_UP

_CRITICAL_VALUE_RULES: dict[str, frozenset[str]] = {
    "1201": frozenset({">90", "<10"}),
    "1202": frozenset({">180", "<10"}),
    "1203": frozenset({">5.0"}),
    "1204": frozenset({">1200", "<60"}),
    "1205": frozenset({">20000", "<0.1"}),
    "3102": frozenset({">32.00", ">32"}),
}

_DIRECT_REF_LITERAL_BY_TEST: dict[str, str] = {
    "260107": "-2.5 - 2.5",
    "2216": "< 130",
}

_HIGH_OVERRIDE_BY_TEST: dict[str, tuple[tuple[Decimal, str], ...]] = {
    "3424": (
        (Decimal("4.99"), "< 5"),
        (Decimal("9.99"), "< 10"),
    ),
    "3435": (
        (Decimal("9.51999"), "< 9.52"),
        (Decimal("6.39999"), "< 6.40"),
    ),
    "3436": (
        (Decimal("9.51999"), "< 9.52"),
        (Decimal("6.39999"), "< 6.40"),
    ),
    "2611": ((Decimal("0.199"), "Dewasa: < 0.20"),),
}

_LOW_NULL_HIGH_OVERRIDE_BY_TEST: dict[str, tuple[tuple[Decimal, str], ...]] = {
    "3835": (
        (Decimal("199.9999"), "<200"),
        (Decimal("149.9999"), "<150"),
    ),
}

_NUMERIC_PLAIN_RE = re.compile(r"^[+-]?(?:\d+(?:\.\d*)?|\.\d+)$")


def clean_str(value: object, *, max_len: int | None = None) -> str:
    """Convert raw DB value to stripped text, converting ``None`` to ``''``."""
    if value is None:
        return ""
    text_val = str(value).strip()
    if max_len is not None and len(text_val) > max_len:
        return text_val[:max_len]
    return text_val


def clean_optional_str(value: object, *, max_len: int | None = None) -> str | None:
    """Convert raw DB value to stripped text or ``None`` if empty."""
    cleaned = clean_str(value, max_len=max_len)
    return cleaned if cleaned else None


def _parse_decimal(value: object) -> Decimal | None:
    if value is None or isinstance(value, bool):
        return None
    if isinstance(value, Decimal):
        return value if value.is_finite() else None
    if isinstance(value, int):
        return Decimal(value)
    if isinstance(value, float):
        try:
            d = Decimal(str(value))
            return d if d.is_finite() else None
        except InvalidOperation:
            return None
    text_val = str(value).strip()
    if not text_val or not _NUMERIC_PLAIN_RE.match(text_val):
        return None
    try:
        d = Decimal(text_val)
        return d if d.is_finite() else None
    except InvalidOperation:
        return None


def _quantize_decimal(num: Decimal, decimals: int | None) -> str:
    if decimals is None or decimals < 0:
        normalized = num.normalize()
        text_val = format(normalized, "f")
        if "." in text_val:
            text_val = text_val.rstrip("0").rstrip(".")
        return "0" if text_val in ("-0", "") else text_val

    places = min(decimals, 8)
    quant = Decimal("1") if places == 0 else Decimal(f"1e-{places}")
    rounded = num.quantize(quant, rounding=ROUND_HALF_UP)
    if rounded == 0:
        rounded = Decimal("0").quantize(quant)
    return format(rounded, "f")


def format_value_result(
    raw_value: object,
    dec_primary_unit: int | None,
    test_comment: str,
) -> str:
    """Apply rounding/comment substitution matching legacy ``ValueResult`` rules."""
    if raw_value is None:
        return ""

    raw_str = str(raw_value).strip()
    if not raw_str:
        return ""

    num = _parse_decimal(raw_value)
    if num is not None:
        if dec_primary_unit is not None and dec_primary_unit >= 0:
            return _quantize_decimal(num, dec_primary_unit)
        return raw_str

    if "(!)" in raw_str:
        return test_comment.strip()

    return raw_str


def resolve_method(group_name: str, ref_method: str | None) -> str:
    """Resolve laboratory method with legacy ``HITUNG JENIS`` override."""
    if group_name.strip().upper() == "HITUNG JENIS":
        return "Optical, Cytochemical & Microscopy"
    return clean_str(ref_method, max_len=255)


def resolve_flag(
    test_code: str,
    formatted_value: str,
    raw_value: object,
    flag_status: str | None,
) -> str:
    """Resolve abnormal/critical flag status from Infinity flag or value overrides."""
    fs = (flag_status or "").upper()
    if "TPL" in fs or "TPH" in fs:
        return "KRITIS"
    if "TL" in fs:
        return "L"
    if "TH" in fs:
        return "H"

    rule_set = _CRITICAL_VALUE_RULES.get(test_code)
    if rule_set:
        for candidate in (formatted_value, clean_str(raw_value)):
            compact = "".join(candidate.split())
            if compact in rule_set:
                return "KRITIS"
    return ""


def format_ref_range(
    test_code: str,
    ref_literal: str | None,
    ref_low: object,
    ref_high: object,
    dec_primary_unit: int | None,
) -> str:
    """Format reference range string with test-specific overrides and leading zeros."""
    literal_clean = clean_str(ref_literal)
    if literal_clean:
        return literal_clean[:30]

    direct = _DIRECT_REF_LITERAL_BY_TEST.get(test_code)
    if direct is not None:
        return direct

    low_dec = _parse_decimal(ref_low)
    high_dec = _parse_decimal(ref_high)

    if high_dec is not None and test_code in _HIGH_OVERRIDE_BY_TEST:
        for target_high, label in _HIGH_OVERRIDE_BY_TEST[test_code]:
            if high_dec == target_high:
                return label

    if low_dec is None and high_dec is not None:
        if test_code in _LOW_NULL_HIGH_OVERRIDE_BY_TEST:
            for target_high, label in _LOW_NULL_HIGH_OVERRIDE_BY_TEST[test_code]:
                if high_dec == target_high:
                    return label
        if test_code == "3108":
            return "< 30"

    if low_dec is not None and high_dec is not None:
        low_str = _quantize_decimal(low_dec, dec_primary_unit)
        high_str = _quantize_decimal(high_dec, dec_primary_unit)
        return f"{low_str} - {high_str}"[:30]

    if low_dec is not None and high_dec is None:
        low_str = _quantize_decimal(low_dec, dec_primary_unit)
        return f">= {low_str}"[:30]

    if low_dec is None and high_dec is not None:
        high_str = _quantize_decimal(high_dec, dec_primary_unit)
        if high_dec >= 1:
            return f"<={high_str}"[:30]
        return f"<= {high_str}"[:30]

    return ""


def parse_date_only(value: object) -> date | None:
    """Parse ODBC date/datetime/string into Python ``date``."""
    if value is None:
        return None
    if isinstance(value, datetime):
        return value.date()
    if isinstance(value, date):
        return value
    text_val = str(value).strip()
    if not text_val:
        return None
    for fmt in ("%Y-%m-%d", "%Y.%m.%d", "%Y%m%d", "%d/%m/%Y"):
        try:
            return datetime.strptime(text_val[:10], fmt).date()
        except ValueError:
            continue
    try:
        return datetime.fromisoformat(text_val).date()
    except ValueError:
        return None


def parse_time_only(value: object) -> time | None:
    """Parse ODBC time, timedelta, Cache seconds-since-midnight, or string into ``time``."""
    if value is None:
        return None
    if isinstance(value, datetime):
        return value.time().replace(microsecond=0)
    if isinstance(value, time):
        return value.replace(microsecond=0)
    if isinstance(value, timedelta):
        total_sec = int(value.total_seconds()) % 86400
        h, rem = divmod(total_sec, 3600)
        m, s = divmod(rem, 60)
        return time(h, m, s)
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        total_sec = int(value)
        if 0 <= total_sec < 86400:
            h, rem = divmod(total_sec, 3600)
            m, s = divmod(rem, 60)
            return time(h, m, s)
        return None
    text_val = str(value).strip()
    if not text_val:
        return None
    if text_val.isdigit() and len(text_val) <= 5:
        total_sec = int(text_val)
        if 0 <= total_sec < 86400:
            h, rem = divmod(total_sec, 3600)
            m, s = divmod(rem, 60)
            return time(h, m, s)
    base_time = text_val.split(".")[0].strip()
    for fmt in ("%H:%M:%S", "%H:%M", "%H%M%S"):
        try:
            return datetime.strptime(base_time, fmt).time()
        except ValueError:
            continue
    return None


def combine_date_and_time(date_val: object, time_val: object) -> datetime | None:
    """Combine Infinity separate date and hour fields into a naive ``datetime``."""
    parsed_date = parse_date_only(date_val)
    if parsed_date is None:
        return None
    parsed_time = parse_time_only(time_val) or time(0, 0, 0)
    return datetime.combine(parsed_date, parsed_time)


def parse_timestamp(value: object) -> datetime | None:
    """Parse ``TS_TSDateTime`` value into a naive ``datetime``."""
    if value is None:
        return None
    if isinstance(value, datetime):
        return value.replace(tzinfo=None)
    if isinstance(value, date):
        return datetime.combine(value, time(0, 0, 0))
    text_val = str(value).strip()
    if not text_val:
        return None
    normalized = text_val.replace("T", " ")
    for fmt in (
        "%Y-%m-%d %H:%M:%S.%f",
        "%Y-%m-%d %H:%M:%S",
        "%Y-%m-%d %H:%M",
        "%Y-%m-%d",
        "%d/%m/%Y %H:%M:%S",
        "%d-%m-%Y %H:%M:%S",
        "%d.%m.%Y %H:%M:%S",
        "%Y/%m/%d %H:%M:%S",
        "%Y.%m.%d %H:%M:%S",
        "%Y%m%d%H%M%S",
        "%Y%m%d",
    ):
        try:
            return datetime.strptime(normalized, fmt)
        except ValueError:
            continue
    try:
        dt = datetime.fromisoformat(text_val)
        return dt.replace(tzinfo=None)
    except ValueError:
        return None


def time_to_seconds(value: object) -> int:
    """Convert Infinity ``ValHour`` to integer seconds since midnight ``[0, 86399]``."""
    parsed = parse_time_only(value)
    if parsed is None:
        return 0
    return parsed.hour * 3600 + parsed.minute * 60 + parsed.second


def seconds_to_time_str(seconds: int) -> str:
    """Format seconds since midnight as ``HH:MM:SS``."""
    clamped = max(0, min(86399, int(seconds)))
    h, rem = divmod(clamped, 3600)
    m, s = divmod(rem, 60)
    return f"{h:02d}:{m:02d}:{s:02d}"
