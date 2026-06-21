# License Matrix

This repository contains components under multiple licenses. The presence of
MIT-licensed components does not grant MIT rights to the entire Q-HAR-Accel
evaluation package.

本仓库包含多种授权的组件。MIT 组件的存在不代表整个 Q-HAR-Accel Pro 评估包均按 MIT 授权。

The repository-level license overview is `LICENSE` / `LICENSE.md`. The
authoritative boundary is `LICENSE_BOUNDARY.md`. File-level SPDX identifiers,
directory-level notices, release manifests, and signed agreements may provide
narrower terms.

| Path | License / terms | Notes |
| --- | --- | --- |
| `LICENSE`, `LICENSE.md` | Licensing overview | Not a blanket MIT grant. |
| `licenses/MIT.txt` | MIT text | Applies only where a file, directory notice, or manifest says MIT. |
| `licenses/QHAR-COMMERCIAL-EVALUATION.txt` | Commercial evaluation placeholder | Not final legal terms; attorney review required. |
| `LICENSE_BOUNDARY.md` | Split licensing boundary | Controls interpretation when repository display is ambiguous. |
| `README.md`, `QUICKSTART.md`, `docs/`, `reports/` | Per-file SPDX, directory notice, or release manifest | Public docs may be MIT only if marked; evaluation/private docs are not automatically MIT. |
| `python/` | Per-file SPDX; public reference may be MIT | May depend on third-party Python packages listed in `requirements.txt`. |
| `rtl/` | Commercial/evaluation by default unless explicitly marked MIT | No redistribution, sublicensing, production use, or silicon use without written agreement. |
| `tb/`, `tests/golden/` | Evaluation verification material | Golden vectors and expected outputs are not customer redistribution assets. |
| `scripts/` | Per-file SPDX; public reproducibility helpers may be MIT | Commercial/customer scripts require separate terms. |
| `configs/` | Evaluation configuration material | Customer-specific configs require separate ownership terms. |
| `firmware/qhar_pynq_z2/` | Reference evaluation firmware | Not a production SDK or production driver stack. |
| `firmware/esp32_csi_raw/` | Reference capture infrastructure | Not a production capture SDK. |
| `ip/` | Commercial/proprietary by default | Packaged IP, IP-XACT, encrypted netlists, and customer integration packages are not MIT by default. |
| `sdk/` | Commercial/pilot by default unless explicitly marked MIT | Production SDK, DMA, driver, and board support deliverables require signed terms. |
| `commercial/` | Commercial/confidential by default | NDA deck, SOW, pricing, FTO memo, DPA, and contracts are not MIT. |
| `demo_data/` | Placeholder for permitted sample data | Do not add customer data unless rights are documented. |
| `third_party/` | Respective third-party licenses | No such directory is present in RC1; preserve notices if added later. |

## Prior Versions

If a recipient received a prior version under a different license, rights to
that prior version are governed by the license terms that applied to that
version. New terms do not retroactively withdraw rights already granted to
prior copies.

## Third-Party Dependencies

Python dependencies are declared in `requirements.txt` and retain their own
upstream licenses. See `NOTICE.md` for the current dependency notice summary.
