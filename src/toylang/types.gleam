pub type ToyType {
  IntType
  FloatType
  BoolType
  StringType
}

pub fn type_to_string(tp: ToyType) -> String {
  case tp {
    IntType -> "Int"
    FloatType -> "Float"
    BoolType -> "Bool"
    StringType -> "String"
  }
}

pub type Option(a) {
  Some(a)
  None
}

/// This function **will** panic if the option is None.
/// Use carefully
pub fn unsafe_unwrap_option(o: Option(inner)) -> inner {
  case o {
    Some(i) -> i
    None -> panic as "Attempted to unwrap None option"
  }
}

pub fn is_some(o: Option(inner)) -> Bool {
  case o {
    Some(_) -> True
    None -> False
  }
}

pub fn unwrap_or(o: Option(inner), default: inner) -> inner {
  case o {
    Some(s) -> s
    None -> default
  }
}
