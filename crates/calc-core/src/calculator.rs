use rust_decimal::prelude::ToPrimitive;
use rust_decimal::Decimal;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CalcOp {
    Add,
    Sub,
    Mul,
    Div,
}

impl CalcOp {
    pub fn symbol(self) -> &'static str {
        match self {
            CalcOp::Add => "+",
            CalcOp::Sub => "−",
            CalcOp::Mul => "×",
            CalcOp::Div => "÷",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum TriggerMode {
    Immediate = 0,
    OnEquals = 1,
}

impl TriggerMode {
    pub fn from_u8(v: u8) -> Self {
        match v {
            1 => TriggerMode::OnEquals,
            _ => TriggerMode::Immediate,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CalcKey {
    Digit(u8),
    Decimal,
    Clear,
    Negate,
    Percent,
    Op(CalcOp),
    Equals,
    Backspace,
}

impl CalcKey {
    pub fn parse(s: &str) -> Option<Self> {
        match s.trim() {
            "0" => Some(CalcKey::Digit(0)),
            "1" => Some(CalcKey::Digit(1)),
            "2" => Some(CalcKey::Digit(2)),
            "3" => Some(CalcKey::Digit(3)),
            "4" => Some(CalcKey::Digit(4)),
            "5" => Some(CalcKey::Digit(5)),
            "6" => Some(CalcKey::Digit(6)),
            "7" => Some(CalcKey::Digit(7)),
            "8" => Some(CalcKey::Digit(8)),
            "9" => Some(CalcKey::Digit(9)),
            "." | "," => Some(CalcKey::Decimal),
            "AC" | "C" | "clear" => Some(CalcKey::Clear),
            "+/-" | "±" | "negate" => Some(CalcKey::Negate),
            "%" | "percent" => Some(CalcKey::Percent),
            "+" | "add" => Some(CalcKey::Op(CalcOp::Add)),
            "-" | "−" | "sub" => Some(CalcKey::Op(CalcOp::Sub)),
            "*" | "×" | "x" | "mul" => Some(CalcKey::Op(CalcOp::Mul)),
            "/" | "÷" | "div" => Some(CalcKey::Op(CalcOp::Div)),
            "=" | "equals" => Some(CalcKey::Equals),
            "backspace" | "del" | "⌫" => Some(CalcKey::Backspace),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, Copy)]
enum CalcNum {
    Dec(Decimal),
    Float(f64),
}

impl CalcNum {
    fn zero() -> Self {
        CalcNum::Dec(Decimal::ZERO)
    }

    fn from_str_input(s: &str) -> Self {
        if let Ok(d) = s.parse::<Decimal>() {
            CalcNum::Dec(d)
        } else {
            CalcNum::Float(s.parse::<f64>().unwrap_or(0.0))
        }
    }

    fn to_f64(self) -> f64 {
        match self {
            CalcNum::Dec(d) => d.to_f64().unwrap_or(0.0),
            CalcNum::Float(f) => f,
        }
    }

    fn is_zero(self) -> bool {
        match self {
            CalcNum::Dec(d) => d.is_zero(),
            CalcNum::Float(f) => f == 0.0,
        }
    }

    fn negate(self) -> Self {
        match self {
            CalcNum::Dec(d) => CalcNum::Dec(-d),
            CalcNum::Float(f) => CalcNum::Float(-f),
        }
    }

    fn apply(self, op: CalcOp, rhs: Self) -> Option<Self> {
        match (self, rhs) {
            (CalcNum::Dec(a), CalcNum::Dec(b)) => {
                let res = match op {
                    CalcOp::Add => a.checked_add(b),
                    CalcOp::Sub => a.checked_sub(b),
                    CalcOp::Mul => a.checked_mul(b),
                    CalcOp::Div => {
                        if b.is_zero() {
                            return None;
                        }
                        a.checked_div(b)
                    }
                };
                if let Some(d) = res {
                    return Some(CalcNum::Dec(d.normalize()));
                }
                let f = Self::apply_f64(self.to_f64(), op, rhs.to_f64())?;
                Some(CalcNum::Float(f))
            }
            _ => {
                let f = Self::apply_f64(self.to_f64(), op, rhs.to_f64())?;
                Some(CalcNum::Float(f))
            }
        }
    }

    fn apply_f64(a: f64, op: CalcOp, b: f64) -> Option<f64> {
        let out = match op {
            CalcOp::Add => a + b,
            CalcOp::Sub => a - b,
            CalcOp::Mul => a * b,
            CalcOp::Div => {
                if b == 0.0 {
                    return None;
                }
                a / b
            }
        };
        if out.is_finite() {
            Some(out)
        } else {
            None
        }
    }

    fn div_100(self) -> Option<Self> {
        self.apply(CalcOp::Div, CalcNum::Dec(Decimal::from(100)))
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CalcSnapshot {
    pub display: String,
    pub raw_display: String,
    pub expression: String,
    pub clear_label: String,
    pub active_op: Option<CalcOp>,
    pub op_highlighted: Option<CalcOp>,
    pub is_error: bool,
    pub unlocked: bool,
}

pub struct CalculatorEngine {
    input_str: String,
    entering: bool,
    current: CalcNum,
    accumulator: Option<CalcNum>,
    pending_op: Option<CalcOp>,
    op_highlighted: Option<CalcOp>,
    last_op: Option<CalcOp>,
    last_rhs: Option<CalcNum>,
    expression: String,
    is_error: bool,
    pin_digits: String,
}

impl Default for CalculatorEngine {
    fn default() -> Self {
        Self::new()
    }
}

impl CalculatorEngine {
    pub fn new() -> Self {
        Self {
            input_str: "0".to_string(),
            entering: false,
            current: CalcNum::zero(),
            accumulator: None,
            pending_op: None,
            op_highlighted: None,
            last_op: None,
            last_rhs: None,
            expression: String::new(),
            is_error: false,
            pin_digits: String::new(),
        }
    }

    pub fn reset_all(&mut self) {
        *self = Self::new();
    }

    pub fn snapshot(&self, unlocked: bool) -> CalcSnapshot {
        let raw_display = if self.is_error {
            "Error".to_string()
        } else if self.entering {
            self.input_str.clone()
        } else {
            format_calc_num(self.current)
        };

        let display = if self.is_error {
            "Error".to_string()
        } else {
            format_with_grouping(&raw_display)
        };

        let is_fresh = self.accumulator.is_none()
            && self.pending_op.is_none()
            && !self.entering
            && !self.is_error
            && self.current.is_zero();

        let clear_label = if is_fresh || (self.input_str == "0" && self.entering && self.accumulator.is_none()) {
            "AC"
        } else if self.entering && self.input_str == "0" && self.pending_op.is_some() {
            // After pressing C once when an op was pending, second tap becomes AC
            "AC"
        } else if !self.entering && self.pending_op.is_some() && self.op_highlighted.is_some() {
            "AC"
        } else {
            "C"
        };

        CalcSnapshot {
            display,
            raw_display,
            expression: self.expression.clone(),
            clear_label: clear_label.to_string(),
            active_op: self.pending_op,
            op_highlighted: self.op_highlighted,
            is_error: self.is_error,
            unlocked,
        }
    }

    /// Processes a calculator key and returns an optional PIN candidate string
    /// when conditions for the configured trigger mode are satisfied.
    pub fn press(
        &mut self,
        key: CalcKey,
        expected_pin_len: usize,
        trigger_mode: TriggerMode,
    ) -> Option<String> {
        if self.is_error && key != CalcKey::Clear && !matches!(key, CalcKey::Digit(_)) {
            return None;
        }

        match key {
            CalcKey::Clear => {
                self.pin_digits.clear();
                if self.is_error {
                    self.reset_all();
                    return None;
                }
                let is_second_clear = (!self.entering && self.op_highlighted.is_some())
                    || (self.entering && self.input_str == "0");
                if self.pending_op.is_some() && !is_second_clear {
                    // First C clears current operand while keeping pending operator active
                    self.input_str = "0".to_string();
                    self.current = CalcNum::zero();
                    self.entering = true;
                    self.op_highlighted = self.pending_op;
                } else {
                    self.reset_all();
                }
                None
            }
            CalcKey::Digit(d) if d <= 9 => {
                if self.is_error {
                    self.reset_all();
                }
                if self.pending_op.is_none() && !self.entering {
                    self.accumulator = None;
                    self.last_op = None;
                    self.last_rhs = None;
                    self.expression.clear();
                }

                self.op_highlighted = None;

                if !self.entering {
                    self.input_str = char::from(b'0' + d).to_string();
                    self.entering = true;
                    self.pin_digits.clear();
                    if self.pending_op.is_none() {
                        self.pin_digits.push(char::from(b'0' + d));
                    }
                } else {
                    let digit_count = self
                        .input_str
                        .chars()
                        .filter(|c| c.is_ascii_digit())
                        .count();
                    if digit_count < 9 {
                        if self.input_str == "0" {
                            self.input_str = char::from(b'0' + d).to_string();
                        } else if self.input_str == "-0" {
                            self.input_str = format!("-{}", char::from(b'0' + d));
                        } else {
                            self.input_str.push(char::from(b'0' + d));
                        }
                    }
                    if self.pending_op.is_none() && !self.input_str.contains('.') && !self.input_str.starts_with('-') {
                        self.pin_digits.push(char::from(b'0' + d));
                    } else {
                        self.pin_digits.clear();
                    }
                }

                self.current = CalcNum::from_str_input(&self.input_str);

                if trigger_mode == TriggerMode::Immediate
                    && self.pending_op.is_none()
                    && self.pin_digits.len() == expected_pin_len
                {
                    return Some(self.pin_digits.clone());
                }
                None
            }
            CalcKey::Digit(_) => None,
            CalcKey::Decimal => {
                self.pin_digits.clear();
                if self.is_error {
                    self.reset_all();
                }
                if self.pending_op.is_none() && !self.entering {
                    self.accumulator = None;
                    self.expression.clear();
                }
                self.op_highlighted = None;
                if !self.entering {
                    self.input_str = "0.".to_string();
                    self.entering = true;
                } else if !self.input_str.contains('.') {
                    self.input_str.push('.');
                }
                self.current = CalcNum::from_str_input(&self.input_str);
                None
            }
            CalcKey::Backspace => {
                if !self.entering || self.is_error {
                    return None;
                }
                if self.input_str.len() <= 1 || self.input_str == "-0" {
                    self.input_str = "0".to_string();
                    self.pin_digits.clear();
                } else {
                    self.input_str.pop();
                    if self.input_str == "-" {
                        self.input_str = "0".to_string();
                    }
                    if !self.pin_digits.is_empty() {
                        self.pin_digits.pop();
                    }
                }
                self.current = CalcNum::from_str_input(&self.input_str);
                None
            }
            CalcKey::Negate => {
                self.pin_digits.clear();
                if self.entering {
                    if self.input_str.starts_with('-') {
                        self.input_str.remove(0);
                    } else {
                        self.input_str.insert(0, '-');
                    }
                    self.current = CalcNum::from_str_input(&self.input_str);
                } else {
                    self.current = self.current.negate();
                }
                None
            }
            CalcKey::Percent => {
                self.pin_digits.clear();
                let pct = match (self.pending_op, self.accumulator) {
                    (Some(CalcOp::Add | CalcOp::Sub), Some(acc)) => {
                        self.current
                            .div_100()
                            .and_then(|frac| acc.apply(CalcOp::Mul, frac))
                    }
                    _ => self.current.div_100(),
                };
                match pct {
                    Some(v) => {
                        self.current = v;
                        self.entering = false;
                        self.input_str = format_calc_num(v);
                    }
                    None => {
                        self.is_error = true;
                    }
                }
                None
            }
            CalcKey::Op(op) => {
                self.pin_digits.clear();
                self.last_op = None;
                self.last_rhs = None;

                if self.op_highlighted.is_some() && !self.entering {
                    // User tapped another operator before entering rhs -> replace pending op
                    self.pending_op = Some(op);
                    self.op_highlighted = Some(op);
                    if let Some(acc) = self.accumulator {
                        self.expression = format!("{} {}", format_with_grouping(&format_calc_num(acc)), op.symbol());
                    }
                    return None;
                }

                if let (Some(prev_op), Some(acc)) = (self.pending_op, self.accumulator) {
                    match acc.apply(prev_op, self.current) {
                        Some(res) => {
                            self.current = res;
                            self.accumulator = Some(res);
                        }
                        None => {
                            self.is_error = true;
                            self.pending_op = None;
                            self.op_highlighted = None;
                            return None;
                        }
                    }
                } else {
                    self.accumulator = Some(self.current);
                }

                self.pending_op = Some(op);
                self.op_highlighted = Some(op);
                self.entering = false;
                if let Some(acc) = self.accumulator {
                    self.expression = format!("{} {}", format_with_grouping(&format_calc_num(acc)), op.symbol());
                }
                None
            }
            CalcKey::Equals => {
                let candidate = if trigger_mode == TriggerMode::OnEquals
                    && self.pending_op.is_none()
                    && self.pin_digits.len() == expected_pin_len
                {
                    Some(self.pin_digits.clone())
                } else {
                    None
                };
                self.pin_digits.clear();
                self.op_highlighted = None;

                if let (Some(op), Some(acc)) = (self.pending_op, self.accumulator) {
                    let rhs = self.current;
                    let lhs_str = format_with_grouping(&format_calc_num(acc));
                    let rhs_str = format_with_grouping(&format_calc_num(rhs));
                    match acc.apply(op, rhs) {
                        Some(res) => {
                            self.current = res;
                            self.accumulator = Some(res);
                            self.last_op = Some(op);
                            self.last_rhs = Some(rhs);
                            self.pending_op = None;
                            self.entering = false;
                            self.expression = format!("{} {} {}", lhs_str, op.symbol(), rhs_str);
                        }
                        None => {
                            self.is_error = true;
                            self.pending_op = None;
                            self.accumulator = None;
                            self.entering = false;
                            self.expression.clear();
                        }
                    }
                } else if let (Some(op), Some(rhs)) = (self.last_op, self.last_rhs) {
                    let lhs_str = format_with_grouping(&format_calc_num(self.current));
                    let rhs_str = format_with_grouping(&format_calc_num(rhs));
                    match self.current.apply(op, rhs) {
                        Some(res) => {
                            self.current = res;
                            self.accumulator = Some(res);
                            self.entering = false;
                            self.expression = format!("{} {} {}", lhs_str, op.symbol(), rhs_str);
                        }
                        None => {
                            self.is_error = true;
                            self.last_op = None;
                            self.last_rhs = None;
                            self.accumulator = None;
                            self.entering = false;
                            self.expression.clear();
                        }
                    }
                } else {
                    self.entering = false;
                }

                candidate
            }
        }
    }
}

fn format_calc_num(n: CalcNum) -> String {
    match n {
        CalcNum::Dec(d) => {
            let norm = d.normalize();
            let s = norm.to_string();
            let neg = s.starts_with('-');
            let unsigned = s.strip_prefix('-').unwrap_or(&s);
            let digits_only = unsigned.replace('.', "");
            let int_len = unsigned.split('.').next().map(|p| p.len()).unwrap_or(0);
            if int_len > 9 || (digits_only.len() > 12 && unsigned.starts_with("0.00000")) {
                return format_scientific(n.to_f64());
            }
            if unsigned.len() > 11 && unsigned.contains('.') {
                let rounded = round_decimal_for_display(norm);
                return rounded;
            }
            if neg && norm.is_zero() {
                "0".to_string()
            } else {
                s
            }
        }
        CalcNum::Float(f) => format_scientific(f),
    }
}

fn round_decimal_for_display(d: Decimal) -> String {
    let f = d.to_f64().unwrap_or(0.0);
    if f.abs() >= 1e9 || (f != 0.0 && f.abs() < 1e-7) {
        return format_scientific(f);
    }
    let s = d.round_dp(8).normalize().to_string();
    if s == "-0" {
        "0".to_string()
    } else {
        s
    }
}

fn format_scientific(f: f64) -> String {
    if !f.is_finite() {
        return "Error".to_string();
    }
    if f == 0.0 {
        return "0".to_string();
    }
    let abs = f.abs();
    if abs < 1e9 && abs >= 1e-7 {
        let s = format!("{:.8}", f);
        let trimmed = trim_decimal_zeros(&s);
        if trimmed == "-0" {
            return "0".to_string();
        }
        return trimmed;
    }
    let raw = format!("{:.5e}", f);
    if let Some((mant, exp)) = raw.split_once('e') {
        let clean_mant = trim_decimal_zeros(mant);
        format!("{}e{}", clean_mant, exp)
    } else {
        raw
    }
}

fn trim_decimal_zeros(s: &str) -> String {
    if !s.contains('.') {
        return s.to_string();
    }
    let mut out = s.trim_end_matches('0').to_string();
    if out.ends_with('.') {
        out.pop();
    }
    out
}

fn format_with_grouping(raw: &str) -> String {
    if raw == "Error" || raw.contains('e') || raw.contains('E') {
        return raw.to_string();
    }
    let (neg, body) = if let Some(rest) = raw.strip_prefix('-') {
        ("-", rest)
    } else {
        ("", raw)
    };
    let (int_part, frac_part) = match body.split_once('.') {
        Some((i, f)) => (i, Some(f)),
        None => (body, None),
    };

    let mut grouped = String::with_capacity(int_part.len() + int_part.len() / 3);
    for (idx, ch) in int_part.chars().rev().enumerate() {
        if idx > 0 && idx % 3 == 0 {
            grouped.push(',');
        }
        grouped.push(ch);
    }
    let grouped_int: String = grouped.chars().rev().collect();
    match frac_part {
        Some(f) => format!("{}{}.{}", neg, grouped_int, f),
        None => format!("{}{}", neg, grouped_int),
    }
}
