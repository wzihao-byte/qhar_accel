from __future__ import annotations

import argparse

import torch

from .datasets import get_dataloaders
from .utils import (
    build_model_from_config,
    ensure_dir,
    evaluate_model,
    load_yaml,
    resolve_device,
    resolve_project_path,
    save_confusion_matrix_csv,
    save_json,
    save_predictions_csv,
    seed_everything,
)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Evaluate Tiny CSI CNN checkpoint.")
    parser.add_argument("--config", type=str, required=True, help="Path to YAML config.")
    parser.add_argument("--checkpoint", type=str, required=True, help="Path to checkpoint_best.pt.")
    parser.add_argument(
        "--report_fpr_on_class",
        type=int,
        default=None,
        help="If set, also print per-class FPR and FNR for the given class index.",
    )
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    config = load_yaml(resolve_project_path(args.config))
    train_cfg = config.get("train", {})
    dataset_cfg = config.get("dataset", {})
    output_cfg = config.get("output", {})

    seed = int(train_cfg.get("seed", 42))
    seed_everything(seed)

    device = resolve_device(train_cfg.get("device", "auto"))
    dataloaders = get_dataloaders(
        dataset_name=dataset_cfg.get("name", "synthetic"),
        data_root=resolve_project_path(dataset_cfg.get("data_root", "data")),
        batch_size=int(train_cfg.get("batch_size", 64)),
        num_workers=int(train_cfg.get("num_workers", 0)),
        seed=seed,
    )

    model = build_model_from_config(config).to(device)
    checkpoint_path = resolve_project_path(args.checkpoint)
    checkpoint = torch.load(checkpoint_path, map_location=device)
    state_dict = checkpoint.get("model_state_dict", checkpoint)
    model.load_state_dict(state_dict)

    num_classes = int(dataset_cfg.get("num_classes", 7))
    criterion = torch.nn.CrossEntropyLoss()
    result = evaluate_model(
        model=model,
        dataloader=dataloaders["test"],
        device=device,
        num_classes=num_classes,
        criterion=criterion,
    )

    out_dir = ensure_dir(resolve_project_path(output_cfg.get("out_dir", "reports/accuracy/fp32")))
    metrics = {
        **result["metrics"],
        "checkpoint": str(checkpoint_path),
        "split": "test",
        "device": str(device),
    }
    save_json(metrics, out_dir / "test_metrics.json")
    save_confusion_matrix_csv(out_dir / "confusion_matrix.csv", result["confusion_matrix"])
    save_predictions_csv(
        out_dir / "predictions.csv",
        labels=result["labels"],
        predictions=result["predictions"],
        logits=result["logits"],
    )

    print(
        f"test_loss={float(metrics['loss']):.4f} "
        f"test_acc={float(metrics['accuracy']):.4f} "
        f"test_macro_f1={float(metrics['macro_f1']):.4f}"
    )

    if args.report_fpr_on_class is not None:
        cls = int(args.report_fpr_on_class)
        per_class = result["metrics"].get("per_class", {})
        entry = per_class.get(cls)
        if entry is None:
            entry = per_class.get(str(cls))
        if entry is None:
            raise ValueError(
                f"per-class metrics for class {cls} not found in evaluator output."
            )
        print(
            f"class={cls} fpr={float(entry['fpr']):.4f} "
            f"fnr={float(entry['fnr']):.4f} "
            f"support_positive={int(entry['support_positive'])} "
            f"support_negative={int(entry['support_negative'])}"
        )


if __name__ == "__main__":
    main()
