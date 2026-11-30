"""Shared identity and tokenizer for training and export."""

MODEL_ID = "google/gemma-4-E4B-it"
MODEL_REVISION = "4ecc2ba63bcac23ba4a767fc87025b1450f84c9c"
LLAMA_CPP_REVISION = "3b4d6ab3f79651935fba1dd93732f29022a7f5f5"


def load_tokenizer():
    from transformers import AutoTokenizer

    return AutoTokenizer.from_pretrained(MODEL_ID, revision=MODEL_REVISION)
