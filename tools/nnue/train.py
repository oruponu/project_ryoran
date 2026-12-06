"""Train the float NNUE model on labeled PackedSfenValue files."""

import argparse
import time
from pathlib import Path

import torch
from torch.utils.data import DataLoader

from dataset import PsvDataset, collate
from model import OUTPUT_SCALE, NnueModel


def compute_loss(model, batch, result_weight=0.0):
    *features, score, result = batch
    pred = torch.sigmoid(model(*features))
    target = torch.sigmoid(score / OUTPUT_SCALE)
    if result_weight:
        target = (1.0 - result_weight) * target + result_weight * (result + 1.0) / 2.0
    return torch.mean((pred - target) ** 2)


def make_loader(dataset, batch_size, workers):
    return DataLoader(dataset, batch_size=batch_size, num_workers=workers, collate_fn=collate)


@torch.no_grad()
def validate(model, loader, device, result_weight):
    model.eval()
    total, count = 0.0, 0
    for batch in loader:
        batch = [t.to(device) for t in batch]
        n = len(batch[-1])
        total += compute_loss(model, batch, result_weight).item() * n
        count += n
    return total / max(1, count)


def default_device():
    return "mps" if torch.backends.mps.is_available() else "cpu"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", nargs="+", required=True)
    parser.add_argument("--val", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--epochs", type=int, default=10)
    parser.add_argument("--batch-size", type=int, default=16384)
    parser.add_argument("--lr", type=float, default=1e-3)
    parser.add_argument("--lr-decay", type=float, default=1.0, help="learning rate factor applied after each epoch")
    parser.add_argument("--device", default=default_device())
    parser.add_argument("--workers", type=int, default=4)
    parser.add_argument("--seed", type=int, default=0)
    parser.add_argument("--result-weight", type=float, default=0.0)
    args = parser.parse_args()

    torch.manual_seed(args.seed)
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    train_set = PsvDataset(args.data, seed=args.seed)
    val_set = PsvDataset([args.val], shuffle=False)
    val_loader = make_loader(val_set, args.batch_size, args.workers)
    model = NnueModel().to(args.device)
    optimizer = torch.optim.Adam(model.parameters(), lr=args.lr)
    scheduler = torch.optim.lr_scheduler.ExponentialLR(optimizer, gamma=args.lr_decay)
    for epoch in range(1, args.epochs + 1):
        model.train()
        train_set.set_epoch(epoch)
        start = time.time()
        lr = optimizer.param_groups[0]["lr"]
        total, count = 0.0, 0
        for batch in make_loader(train_set, args.batch_size, args.workers):
            batch = [t.to(args.device) for t in batch]
            loss = compute_loss(model, batch, args.result_weight)
            optimizer.zero_grad()
            loss.backward()
            optimizer.step()
            total += loss.item() * len(batch[-1])
            count += len(batch[-1])
        scheduler.step()
        val_loss = validate(model, val_loader, args.device, args.result_weight)
        torch.save(model.state_dict(), out / f"epoch-{epoch:03d}.pt")
        print(
            f"epoch {epoch:03d} lr {lr:.2e} train {total / count:.6f} val {val_loss:.6f} "
            f"time {time.time() - start:.0f}s",
            flush=True,
        )


if __name__ == "__main__":
    main()
