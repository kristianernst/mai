"""Train and export the on-device temporal convolutional network. Inputs come from examples.sh."""
import argparse
from pathlib import Path

import coremltools as ct
import numpy as np
import torch
from torch import nn

LABELS = "other still walk groove wave clap armsUp circle armWave kicks pump".split()
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("work", type=Path)
parser.add_argument("--width", type=int, default=48, help="first two convolution widths, last is two thirds as wide")
parser.add_argument("--seed", type=int, default=73)
parser.add_argument("--device", choices=["cpu", "mps"], default="cpu")
parser.add_argument("--output", type=Path)
parser.add_argument("--paired", action="store_true", help="use the same batch order across different network widths")
args = parser.parse_args()
if args.width < 3 or args.width % 3:
    parser.error("width must be a positive multiple of three")
torch.manual_seed(args.seed)
torch.set_num_threads(3)


def examples(name):
    rows = np.fromfile(args.work / (name + ".bin"), dtype=np.float32).reshape(-1, 337)
    return torch.from_numpy(rows[:, 1:].copy()).reshape(-1, 12, 28), torch.from_numpy(rows[:, 0]).long()


x, y = examples("train")
val, truth = examples("validation")
print("Training windows", torch.bincount(y).tolist())
w, last = args.width, args.width * 2 // 3
model = nn.Sequential(
    nn.Conv1d(28, w, 3), nn.BatchNorm1d(w), nn.ReLU(),
    nn.Conv1d(w, w, 3), nn.BatchNorm1d(w), nn.ReLU(),
    nn.Conv1d(w, last, 3), nn.BatchNorm1d(last), nn.ReLU(),
    nn.AvgPool1d(6), nn.Flatten(), nn.Linear(last, len(LABELS)),
).to(args.device)
print("Width", w, "parameters", sum(p.numel() for p in model.parameters()), "seed", args.seed, "device", args.device)
order = torch.Generator().manual_seed(args.seed) if args.paired else None
train = x.transpose(1, 2).to(args.device)
y = y.to(args.device)
validation = val.transpose(1, 2).to(args.device)
loss = nn.CrossEntropyLoss(label_smoothing=0.015)
opt = torch.optim.AdamW(model.parameters(), lr=0.003)
schedule = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=22)
for epoch in range(22):
    model.train()
    for i in torch.randperm(len(x), generator=order).to(args.device).split(256):
        opt.zero_grad()
        loss(model(train[i]), y[i]).backward()
        opt.step()
    schedule.step()
    model.eval()
    with torch.no_grad():
        probabilities = model(validation).softmax(1).cpu()
        scores, result = probabilities.max(1)
        print(f"Epoch {epoch+1:2d} validation accuracy {(result == truth).float().mean():.3f}")

for i, label in enumerate(LABELS):
    assigned = (result == i) & (scores >= 0.83)
    hits = ((truth == i) & assigned).sum()
    print(f"{label:8s} n={(truth == i).sum():3d} high-confidence precision={hits / assigned.sum():.3f} recall={hits / (truth == i).sum():.3f}")

net = nn.Sequential(model.cpu(), nn.Softmax(dim=1)).eval()
test = torch.zeros(1, 28, 12)
out = ct.convert(torch.jit.trace(net, test), inputs=[ct.TensorType(name="poses", shape=test.shape)],
                 outputs=[ct.TensorType(name="scores")], convert_to="neuralnetwork",
                 compute_units=ct.ComputeUnit.CPU_ONLY)
out.short_description = "Juju dance motion from 1.1 seconds of normalized body joints"
out.input_description["poses"] = "One dancer, 28 features x 12 frames at 10 Hz"
out.output_description["scores"] = " ".join(LABELS)
for i in range(0, len(val), 97):
    prediction = out.predict({"poses": val[i:i+1].transpose(1, 2).contiguous().numpy()})["scores"]
    np.testing.assert_allclose(prediction.flatten(), probabilities[i].numpy(), atol=0.001)
out.save(str(args.output or args.work / "DanceMotion.mlmodel"))
