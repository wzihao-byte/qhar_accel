from __future__ import annotations

import argparse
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


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Train Tiny CSI CNN in FP32.")
    parser.add_argument(
        "--config",
        type=str,
        required=True,
        help="Path to YAML config, for example configs/tiny_csi_cnn.yaml.",
    )
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    config_path = resolve_project_path(args.config)
    config = load_yaml(config_path)

    train_cfg = config.get("train", {})
    dataset_cfg = config.get("dataset", {})
    output_cfg = config.get("output", {})

    seed = int(train_cfg.get("seed", 42))
    seed_everything(seed)

    out_dir = ensure_dir(resolve_project_path(output_cfg.get("out_dir", "reports/accuracy/fp32")))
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
    criterion = torch.nn.CrossEntropyLoss()
    optimizer = torch.optim.Adam(
        model.parameters(),
        lr=float(train_cfg.get("lr", 0.001)),
        weight_decay=float(train_cfg.get("weight_decay", 0.0001)),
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
            torch.save(
                {
                    "epoch": epoch,
                    "model_state_dict": model.state_dict(),
                    "optimizer_state_dict": optimizer.state_dict(),
                    "config": config,
                    "val_metrics": val_metrics,
                    "train_loss": train_loss,
                },
                out_dir / "checkpoint_best.pt",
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


if __name__ == "__main__":
    main()
