"""
title: Калькулятор (Qwen Remote)
author: iZothop
version: 1.0.0
description: Точные арифметические и побитовые вычисления без исполнения произвольного кода.
"""
import ast
import json
import math

_ALLOWED_FUNCS = {
    "abs": abs,
    "round": round,
    "min": min,
    "max": max,
    "pow": pow,
    "sqrt": math.sqrt,
    "u32": lambda x: int(x) & 0xFFFFFFFF,
}
_OPS = {
    ast.Add: lambda a, b: a + b,
    ast.Sub: lambda a, b: a - b,
    ast.Mult: lambda a, b: a * b,
    ast.Div: lambda a, b: a / b,
    ast.FloorDiv: lambda a, b: a // b,
    ast.Mod: lambda a, b: a % b,
    ast.Pow: lambda a, b: a ** b,
    ast.LShift: lambda a, b: int(a) << int(b),
    ast.RShift: lambda a, b: int(a) >> int(b),
    ast.BitAnd: lambda a, b: int(a) & int(b),
    ast.BitOr: lambda a, b: int(a) | int(b),
    ast.BitXor: lambda a, b: int(a) ^ int(b),
}
_UNARY = {
    ast.UAdd: lambda a: +a,
    ast.USub: lambda a: -a,
    ast.Invert: lambda a: ~int(a),
}


def _eval_node(node, depth=0):
    if depth > 40:
        raise ValueError("Expression too deeply nested")
    if isinstance(node, ast.Expression):
        return _eval_node(node.body, depth + 1)
    if isinstance(node, ast.Constant) and isinstance(node.value, (int, float)) and not isinstance(node.value, bool):
        return node.value
    if isinstance(node, ast.BinOp) and type(node.op) in _OPS:
        left = _eval_node(node.left, depth + 1)
        right = _eval_node(node.right, depth + 1)
        if isinstance(node.op, ast.Pow) and abs(right) > 1000:
            raise ValueError("Exponent too large")
        return _OPS[type(node.op)](left, right)
    if isinstance(node, ast.UnaryOp) and type(node.op) in _UNARY:
        return _UNARY[type(node.op)](_eval_node(node.operand, depth + 1))
    if isinstance(node, ast.Call) and isinstance(node.func, ast.Name) and node.func.id in _ALLOWED_FUNCS:
        args = [_eval_node(a, depth + 1) for a in node.args[:8]]
        return _ALLOWED_FUNCS[node.func.id](*args)
    raise ValueError("Unsupported syntax in expression")


class Tools:
    def calculate(self, expression: str) -> str:
        """Вычислить математическое или побитовое выражение (например: '(128 * 45) + 0xFF')."""
        try:
            tree = ast.parse(expression.strip()[:2000], mode="eval")
            res = _eval_node(tree)
            out = {"expression": expression, "result": res}
            if isinstance(res, int):
                out["hex"] = hex(res)
            return json.dumps(out, ensure_ascii=False)
        except Exception as e:
            return json.dumps({"error": str(e)}, ensure_ascii=False)
