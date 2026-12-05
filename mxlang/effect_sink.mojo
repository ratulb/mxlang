# `mxlang::EffectSink`: host side. `mxlang` never performs I/O itself.
from .registry import Effect
from .effect_result import EffectResult

trait EffectSink:
    def resume(self, effect: Effect) raises -> EffectResult: ...
