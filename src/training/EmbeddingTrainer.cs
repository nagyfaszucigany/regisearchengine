using System;
using System.Buffers;
using System.Runtime.CompilerServices;

namespace NeuralSearchTraining;

public sealed class EmbeddingTrainer
{
    public readonly int Dim;
    public EmbeddingTrainer(int dim = 1024) => Dim = dim;

    public float ContrastiveLoss(ReadOnlySpan<float> anchor, ReadOnlySpan<float> positive, ReadOnlySpan<float> negative, float margin = 0.2f)
    {
        if (anchor.Length != Dim || positive.Length != Dim || negative.Length != Dim)
            throw new ArgumentException("Bad embedding dim");

        float ap = 0f, an = 0f;
        for (int i = 0; i < Dim; i++)
        {
            ap += anchor[i] * positive[i];
            an += anchor[i] * negative[i];
        }
        // max(0, margin - ap + an)
        float v = margin - ap + an;
        return v > 0f ? v : 0f;
    }

    public void AdamWUpdate(Span<float> weights, Span<float> grad, Span<float> m, Span<float> v,
        float lr, float beta1, float beta2, float eps, float weightDecay, int step)
    {
        if (weights.Length != grad.Length || weights.Length != m.Length || weights.Length != v.Length)
            throw new ArgumentException("Mismatched buffers");
        float b1t = MathF.Pow(beta1, step);
        float b2t = MathF.Pow(beta2, step);

        for (int i = 0; i < weights.Length; i++)
        {
            float g = grad[i];
            m[i] = beta1 * m[i] + (1f - beta1) * g;
            v[i] = beta2 * v[i] + (1f - beta2) * (g * g);
            float mhat = m[i] / (1f - b1t);
            float vhat = v[i] / (1f - b2t);
            float update = mhat / (MathF.Sqrt(vhat) + eps);
            weights[i] -= lr * (update + weightDecay * weights[i]);
        }
    }
}
