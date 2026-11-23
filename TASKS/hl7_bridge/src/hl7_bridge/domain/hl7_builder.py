"""HL7 v2.5 OML^O21 message builder for new (NW) and cancelled (XO) laboratory orders."""

from __future__ import annotations

import itertools
import threading
from datetime import datetime, timezone
from typing import Literal

from hl7_bridge.domain.models import LabOrder, ValidatorDoctor

_SEQ_LOCK = threading.Lock()
_SEQ_COUNTER = itertools.count(0)


def generate_control_id() -> str:
    """Generate a unique HL7 MSH-10 control ID without sleeping."""
    ts_part = datetime.now(timezone.utc).strftime("%Y%m%d%H%M%S%f")[:-3]
    with _SEQ_LOCK:
        seq = next(_SEQ_COUNTER) % 1000
    return f"{ts_part}{seq:03d}"


def clean_hl7_text(val: object, *, allow_caret: bool = False, fallback: str = "-") -> str:
    """Sanitize HL7 delimiters and line breaks in free-text fields."""
    if val is None:
        return fallback
    text = str(val).replace("\r\n", " ").replace("\r", " ").replace("\n", " ").strip()
    if text in ("", "None"):
        return fallback
    text = text.replace("|", "/")
    if not allow_caret:
        text = text.replace("^", " ")
    return text


def _format_pair(left: object, right: object, fallback_empty: str = "-") -> str:
    left_clean = clean_hl7_text(left, fallback="")
    right_clean = clean_hl7_text(right, fallback="")
    if not left_clean and not right_clean:
        return fallback_empty
    return f"{left_clean or '-'}^{right_clean or '-'}"


def build_oml_o21(
    order: LabOrder,
    validator: ValidatorDoctor,
    control_code: Literal["NW", "XO"],
    *,
    include_cara_bayar_in_orc: bool = True,
    control_id: str | None = None,
) -> tuple[str, str]:
    """Assemble an HL7 v2.5 ``OML^O21`` message for ``NW`` (new) or ``XO`` (cancel).

    Returns ``(control_id, hl7_message)``.
    """
    if not order.items:
        raise ValueError(f"Order {order.no_pendaftaran} has no test items to build OML^O21")

    cid = control_id or generate_control_id()

    norm = clean_hl7_text(order.norm)
    no_reg = clean_hl7_text(order.no_pendaftaran)
    nama_clean = clean_hl7_text(order.nama_pasien)
    dob_str = order.tanggal_lahir.strftime("%Y%m%d") if order.tanggal_lahir else "-"
    sex_eng = clean_hl7_text(order.kd_kelamin_eng)
    sex_ind = clean_hl7_text(order.kd_kelamin_ind)
    no_hp = clean_hl7_text(order.no_hp)
    alamat = clean_hl7_text(order.alamat)
    email = clean_hl7_text(order.email, fallback="")
    age = clean_hl7_text(order.age_string())

    val_nama = clean_hl7_text(validator.nama_dokter, fallback="")
    val_sip = clean_hl7_text(validator.sip_dokter, fallback="")
    val_kd = clean_hl7_text(validator.kd_dokter, fallback="")
    kode_dokter = clean_hl7_text(order.kode_dokter_pengirim)
    nama_dokter = clean_hl7_text(order.nama_dokter_pengirim)
    dokter_pair = "-" if kode_dokter == "-" and nama_dokter == "-" else f"{kode_dokter}^{nama_dokter}"

    diagnosa = clean_hl7_text(order.diagnosa)
    no_urut_lab = clean_hl7_text(order.no_urut_lab)
    visit_number = clean_hl7_text(order.visit_number, fallback="")
    order_number = clean_hl7_text(order.order_number, fallback="")
    tgl_daftar_waktu = order.order_datetime.strftime("%Y%m%d%H%M%S")
    cara_bayar = clean_hl7_text(order.cara_bayar, fallback="")

    rujukan_pair = _format_pair(order.ward_id, order.ward_name)
    ruang_pair = _format_pair(order.kd_poli, order.nm_poli)

    msh = (
        f"MSH|^~\\&|BIL|RSUPFATMAWATI|INFINITY|Laboratory|{cid}"
        f"||OML^O21|{cid}|P|2.5|||AL|ER"
    )
    pid = (
        f"PID|{norm}|{norm}|{norm}||{nama_clean}^{nama_clean}||{dob_str}"
        f"|{sex_eng}|{sex_ind}|{no_hp}|{alamat}|{email}|{age}|"
    )
    pv1 = (
        f"PV1|1|U|||{val_nama}|{val_sip}|{val_kd}|||{no_reg}|RS|||||||| ^^{kode_dokter}^^^^^^|"
    )

    if control_code == "NW":
        orc_8 = ""
        orc_10 = cara_bayar if include_cara_bayar_in_orc else ""
    else:
        orc_8 = "A"
        orc_10 = ""

    orc = (
        f"ORC|{control_code}|{no_reg}|{diagnosa}|{no_urut_lab}|{visit_number}|{order_number}"
        f"|{age}|{orc_8}|{tgl_daftar_waktu}|{orc_10}||{dokter_pair}|{rujukan_pair}|{ruang_pair}||||||"
    )

    obrs = [
        f"OBR|{idx}|||{clean_hl7_text(item.kode_tindakan)}^{clean_hl7_text(item.nama_tindakan)}||||||||A"
        for idx, item in enumerate(order.items, start=1)
    ]

    hl7_message = "\r".join([msh, pid, pv1, orc, *obrs]) + "\r"
    return cid, hl7_message
