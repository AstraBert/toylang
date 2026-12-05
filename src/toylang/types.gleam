pub type ToyType {
  IntType
  FloatType
  BoolType
}

pub fn type_to_string(tp: ToyType) -> String {
  case tp {
    IntType -> "Int"
    FloatType -> "Float"
    BoolType -> "Bool"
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
