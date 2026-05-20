"""QAT-aware fine-tuning for HWTcnCSI.

This is *not* a deployment-flow QAT (no ``torch.ao.quantization`` runtime).
It injects symmetric per-tensor INT8 fake-quant during training so the FP32
weights settle into a quantization-friendly basin; the actual scales used by
:mod:`python.quantize_ptq` and the RTL test-vector pipeline are still
recomputed from the trained FP32 weights, which keeps the bit-exact RTL
contract untouched.

Usage::

    python -m python.qat_train --config configs/ut_har_hw_tcn_csi_qat.yaml \\
        --seed 42 \\
        --init_checkpoint reports/multiseed/.../seed_42/fp32/checkpoint_best.pt \\
        --out_dir reports/multiseed/.../seed_42/qat
"""

from __future__ import annotations

import argparse
from pathlib import Path
from typing import Any

import torch

from .datasets import get_dataloaders
from .utils import (
    build_model_from_config,
    ensure_dir,
    evaluate_model,
    load_yaml,
    model_summary_text,
    resolve_device,
    resolve_project_path,
    save_json,
    save_yaml,
    seed_everything,
    write_csv_rows,
)


_QAT_KEY_PREFIXES = ("_qat_act_fq.", "_qat_weight_fq.")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="QAT-aware fine-tuning for HWTcnCSI.")
    parser.add_argument("--config", type=str, required=True, help="Path to YAML config.")
    parser.add_argument(
        "--seed",
        type=int,
        default=None,
        help="Override train.seed (also used for dataloader shuffling).",
    )
    parser.add_argument(
        "--init_checkpoint",
        type=str,
        default=None,
        help="Override qat.init_checkpoint (path to FP32 checkpoint used to seed QAT).",
    )
    parser.add_argument(
        "--out_dir",
        type=str,
        default=None,
        help="Override output.out_dir.",
    )
    parser.add_argument(
        "--epochs",
        type=int,
        default=None,
        help="Override train.epochs (useful for smoke tests).",
    )
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    config_path = resolve_project_path(args.config)
    config = load_yaml(config_path)

    train_cfg = config.setdefault("train", {})
    qat_cfg = config.setdefault("qat", {})
    dataset_cfg = config.get("dataset", {})
    output_cfg = config.setdefault("output", {})

    if args.seed is not None:
        train_cfg["seed"] = int(args.seed)
    if args.init_checkpoint is not None:
        qat_cfg["init_checkpoint"] = args.init_checkpoint
    if args.out_dir is not None:
        output_cfg["out_dir"] = args.out_dir
    if args.epochs is not None:
        train_cfg["epochs"] = int(args.epochs)

    if "init_checkpoint" not in qat_cfg:
        raise ValueError(
            "qat.init_checkpoint must be set (either in the YAML or via --init_checkpoint)."
        )

    seed = int(train_cfg.get("seed", 42))
    seed_everything(seed)

    out_dir = ensure_dir(resolve_project_path(output_cfg.get("out_dir", "reports/accuracy/qat")))
    save_yaml(config, out_dir / "config_used.yaml")

    device = resolve_device(train_cfg.get("device", "auto"))
    dataloaders = get_dataloaders(
        dataset_name=dataset_cfg.get("name", "synthetic"),
        data_root=resolve_project_path(dataset_cfg.get("data_root", "data")),
        batch_size=int(train_cfg.get("batch_size", 64)),
        num_workers=int(train_cfg.get("num_workers", 0)),
        seed=seed,
    )

    model = build_model_from_config(config).to(device)

    init_ckpt_path = resolve_project_path(qat_cfg["init_checkpoint"])
    init_ckpt = torch.load(init_ckpt_path, map_location=device)
    init_state = init_ckpt.get("model_state_dict", init_ckpt)
    model.load_state_dict(init_state)
    model.enable_qat(momentum=float(qat_cfg.get("fake_quant_momentum", 0.9)))
    model.to(device)

    criterion = torch.nn.CrossEntropyLoss()
    optimizer = torch.optim.Adam(
        model.parameters(),
        lr=float(train_cfg.get("lr", 1e-4)),
        weight_decay=float(train_cfg.get("weight_decay", 1e-4)),
    )

    input_shape = (
        1,
        int(dataset_cfg.get("channels", 90)),
        int(dataset_cfg.get("time_steps", 250)),
    )
    with (out_dir / "model_summary.txt").open("w", encoding="utf-8", newline="\n") as f:
        f.write(model_summary_text(model, input_shape))

    epochs = int(train_cfg.get("epochs", 20))
    num_classes = int(dataset_cfg.get("num_classes", 7))
    history: list[dict[str, Any]] = []
    best_macro_f1 = -1.0
    best_metrics: dict[str, Any] = {}
    best_epoch = 0

    # Baseline evaluation at epoch 0: shows where the FP32 init lands once
    # symmetric INT8 fake-quant is switched on. Useful for diagnosing whether
    # subsequent training actually helps.
    epoch0 = evaluate_model(
        model=model,
        dataloader=dataloaders["val"],
        device=device,
        num_classes=num_classes,
        criterion=criterion,
    )["metrics"]
    print(
        f"epoch=000/{epochs:03d} init_val_acc={float(epoch0['accuracy']):.4f} "
        f"init_val_macro_f1={float(epoch0['macro_f1']):.4f} (QAT-on baseline)"
    )

    for epoch in range(1, epochs + 1):
        train_loss = train_one_epoch(
            model=model,
            dataloader=dataloaders["train"],
            criterion=criterion,
            optimizer=optimizer,
            device=device,
        )
        val_result = evaluate_model(
            model=model,
            dataloader=dataloaders["val"],
            device=device,
            num_classes=num_classes,
            criterion=criterion,
        )
        val_metrics = val_result["metrics"]
        val_macro_f1 = float(val_metrics["macro_f1"])
        is_best = val_macro_f1 > best_macro_f1

        row = {
            "epoch": epoch,
            "train_loss": train_loss,
            "val_loss": val_metrics["loss"],
            "val_accuracy": val_metrics["accuracy"],
            "val_macro_f1": val_macro_f1,
            "is_best": int(is_best),
        }
        history.append(row)

        if is_best:
            best_macro_f1 = val_macro_f1
            best_epoch = epoch
            best_metrics = dict(val_metrics)
            _save_checkpoint(
                model=model,
                optimizer=optimizer,
                epoch=epoch,
                train_loss=train_loss,
                val_metrics=val_metrics,
                config=config,
                qat_cfg=qat_cfg,
                init_ckpt_path=init_ckpt_path,
                path=out_dir / "checkpoint_best.pt",
            )

        print(
            f"epoch={epoch:03d}/{epochs:03d} "
            f"train_loss={train_loss:.4f} "
            f"val_acc={float(val_metrics['accuracy']):.4f} "
            f"val_macro_f1={val_macro_f1:.4f}"
            + (" *" if is_best else "")
        )

    write_csv_rows(
        out_dir / "training_log.csv",
        ["epoch", "train_loss", "val_loss", "val_accuracy", "val_macro_f1", "is_best"],
        history,
    )

    final_row = history[-1] if history else {}
    save_json(
        {
            "best_epoch": best_epoch,
            "best_val_metrics": best_metrics,
            "final_epoch": final_row,
            "selection_metric": "val_macro_f1",
            "checkpoint": str(out_dir / "checkpoint_best.pt"),
            "device": str(device),
            "qat": {
                "init_checkpoint": str(init_ckpt_path),
                "fake_quant_momentum": float(qat_cfg.get("fake_quant_momentum", 0.9)),
                "epoch0_val_metrics": epoch0,
            },
        },
        out_dir / "metrics.json",
    )


def train_one_epoch(
    model: torch.nn.Module,
    dataloader: torch.utils.data.DataLoader,
    criterion: torch.nn.Module,
    optimizer: torch.optim.Optimizer,
    device: torch.device,
) -> float:
    model.train()
    total_loss = 0.0
    total_samples = 0

    for x, y in dataloader:
        x = x.to(device=device, dtype=torch.float32)
        y = y.to(device=device, dtype=torch.long)

        optimizer.zero_grad(set_to_none=True)
        logits = model(x)
        loss = criterion(logits, y)
        loss.backward()
        optimizer.step()

        batch_size = int(y.shape[0])
        total_loss += float(loss.item()) * batch_size
        total_samples += batch_size

    return total_loss / max(1, total_samples)


def _split_state_dict(state_dict: dict[str, torch.Tensor]) -> tuple[dict, dict]:
    fp32: dict[str, torch.Tensor] = {}
    qat: dict[str, torch.Tensor] = {}
    for key, value in state_dict.items():
        if key.startswith(_QAT_KEY_PREFIXES):
            qat[key] = value
        else:
            fp32[key] = value
    return fp32, qat


def _save_checkpoint(
    model: torch.nn.Module,
    optimizer: torch.optim.Optimizer,
    epoch: int,
    train_loss: float,
    val_metrics: dict[str, Any],
    config: dict[str, Any],
    qat_cfg: dict[str, Any],
    init_ckpt_path: Path,
    path: Path,
) -> None:
    state_dict = model.state_dict()
    fp32_state, qat_state = _split_state_dict(state_dict)
    torch.save(
        {
            "epoch": epoch,
            # ``model_state_dict`` is the FP32-only view so the checkpoint can
            # be loaded into a fresh HWTcnCSI by quantize_ptq / evaluate.
            "model_state_dict": fp32_state,
            # ``qat_buffers_state_dict`` preserves the fake-quant running stats
            # so QAT runs can be resumed by re-enabling QAT and loading both
            # state dicts.
            "qat_buffers_state_dict": qat_state,
            "optimizer_state_dict": optimizer.state_dict(),
            "config": config,
            "val_metrics": val_metrics,
            "train_loss": train_loss,
            "qat": {
                "init_checkpoint": str(init_ckpt_path),
                "fake_quant_momentum": float(qat_cfg.get("fake_quant_momentum", 0.9)),
            },
        },
        path,
    )


if __name__ == "__main__":
    main()
