"""Domain models, RSUP Fatmawati unit mapping rules, and column formatting helpers."""

from __future__ import annotations

from dataclasses import dataclass, field
from datetime import date, datetime

from dateutil.relativedelta import relativedelta


@dataclass(frozen=True, slots=True)
class OrderItem:
    """Single ordered laboratory test item."""

    kode_tindakan: str
    nama_tindakan: str
    tgl_tindakan: datetime | None = None
    sysdatetime: datetime | None = None


@dataclass(frozen=True, slots=True)
class ValidatorDoctor:
    """Clinical pathologist assigned to validate results."""

    dokter_id: str
    nama_dokter: str
    sip_dokter: str
    kd_dokter: str

    @classmethod
    def empty(cls) -> ValidatorDoctor:
        """Fallback placeholder when no validator schedule exists for today."""
        return cls(dokter_id="-", nama_dokter="-", sip_dokter="-", kd_dokter="-")


ValidatorDoctor.EMPTY = ValidatorDoctor.empty()  # type: ignore[attr-defined]


@dataclass(slots=True)
class LabOrder:
    """Normalized laboratory order header and its test items."""

    no_pendaftaran: str
    norm: str
    nama_pasien: str
    gender_id: str | None
    tanggal_lahir: date | None
    alamat: str
    no_hp: str
    email: str
    kd_poli: str
    nm_poli: str
    ward_id: str
    ward_name: str
    kode_dokter_pengirim: str
    nama_dokter_pengirim: str
    diagnosa: str
    cara_bayar: str
    order_datetime: datetime
    visit_number: str
    order_number: str
    no_urut_lab: str = "-"
    nomor_lab: str = ""
    max_item_sysdatetime: datetime | None = None
    items: list[OrderItem] = field(default_factory=list)

    @property
    def kd_kelamin_ind(self) -> str:
        """Indonesian gender label stored in OpenLab and PID-9."""
        if self.gender_id == "0":
            return "P"
        if self.gender_id == "1":
            return "L"
        return "Unknown"

    @property
    def kd_kelamin_eng(self) -> str:
        """HL7 gender code sent in PID-8."""
        if self.gender_id == "0":
            return "F"
        if self.gender_id == "1":
            return "M"
        return "Unknown"

    def age_string(self) -> str:
        """Human-readable patient age at order time."""
        return calculate_age_str(self.tanggal_lahir, self.order_datetime)

    def to_worklist_header_params(self) -> dict[str, object]:
        """Build PostgreSQL ``lis.worklist_header`` parameters with exact column lengths."""
        return {
            "no_pendaftaran": (self.no_pendaftaran or "")[:12],
            "norm": (self.norm or "")[:12],
            "nama": (self.nama_pasien or "-")[:35],
            "tanggal_lahir": self.tanggal_lahir,
            "ruangan": (self.ward_name or "-")[:255],
            "poli_asal": (self.nm_poli or "-")[:255],
            "tanggal_terima": self.order_datetime.strftime("%d/%m/%Y %H:%M:%S")[:35],
            "cara_bayar": (self.cara_bayar or "-")[:35],
            "diagnosa": self.diagnosa or "-",
            "kd_jenis_kelamin": self.kd_kelamin_ind[:100],
            "no_urutlab": (self.no_urut_lab or "-")[:10],
            "rujukan": (self.nm_poli or "-")[:255],
            "alamat": (self.alamat or "-")[:255],
            "visit_number": (self.visit_number or "")[:50],
            "nomor_lab": (self.nomor_lab or "")[:10] or None,
        }

    def to_worklist_tindakan_params(self) -> list[dict[str, object]]:
        """Build bulk parameter dicts for ``lis.worklist_tindakan``."""
        reg = (self.no_pendaftaran or "")[:12]
        rows: list[dict[str, object]] = []
        for item in self.items:
            rows.append(
                {
                    "no_pendaftaran": reg,
                    "kd_tindakan": (item.kode_tindakan or "")[:10],
                    "nm_tindakan": (item.nama_tindakan or "")[:80],
                    "tgl_tindakan": item.tgl_tindakan,
                }
            )
        return rows


def resolve_lab_unit(
    rm_service_unit_id: str | int | None,
) -> tuple[str, str]:
    """Map SIMRS ``registration_mapping.service_unit_id`` to OpenLab/Infinity ``(kd_poli, nm_poli)``."""
    su_str = str(rm_service_unit_id).strip() if rm_service_unit_id is not None else ""
    mapping = {
        "458": ("458", "Lab Induk IGH"),
        "460": ("460", "Lab 24 Jam"),
        "459": ("459", "Lab MCU"),
        "457": ("457", "Lab Induk IRNA"),
        "456": ("456", "Lab Induk IRJ"),
    }
    return mapping.get(su_str, ("456", "Lab Induk IRJ"))


def calculate_age_str(dob: date | None, order_dt: datetime) -> str:
    """Calculate formatted age string ``'{years}th {months}bln {days}hr'``."""
    if dob is None:
        return "-"
    delta = relativedelta(order_dt.date(), dob)
    return f"{delta.years}th {delta.months}bln {delta.days}hr"


def normalize_norm(raw_patient_id: object, no_pendaftaran: str) -> str:
    """Normalize medical record number, falling back to ``no_pendaftaran`` for non-RM cases."""
    if raw_patient_id is None:
        return no_pendaftaran
    cleaned = str(raw_patient_id).strip()
    if cleaned in ("", "None", r"\esc27", "\x1b27"):
        return no_pendaftaran
    return cleaned
