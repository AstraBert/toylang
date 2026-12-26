use std::{
    ffi::{CStr, CString, c_char},
    ops::Div,
};

use num_integer::Integer;

#[unsafe(no_mangle)]
pub extern "C" fn tl_print_int(n: i64) {
    println!("{}", n);
}

#[unsafe(no_mangle)]
pub extern "C" fn tl_print_bool(w: i32) {
    match w {
        0 => println!("False"),
        _ => println!("True"),
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn tl_print_string(l: *const c_char) {
    // safety: ToyLang compiler always
    // ensures valid UTF-8 bytes, NUL-terminated
    let cs = unsafe { CStr::from_ptr(l) };
    // safety: unwrap here is justified
    // by the above
    let s = cs.to_str().unwrap();
    println!("{}", s)
}

#[unsafe(no_mangle)]
pub extern "C" fn tl_string_eq(left: *const c_char, right: *const c_char) -> i32 {
    // safety: ToyLang compiler always
    // ensures valid UTF-8 bytes, NUL-terminated
    let csl = unsafe { CStr::from_ptr(left) };
    let csr = unsafe { CStr::from_ptr(right) };
    if csl == csr {
        return 1;
    }
    0
}

#[unsafe(no_mangle)]
pub extern "C" fn tl_concat(left: *const c_char, right: *const c_char) -> *mut c_char {
    // safety: ToyLang compiler always
    // ensures valid UTF-8 bytes, NUL-terminated
    let csl = unsafe { CStr::from_ptr(left) };
    let csr = unsafe { CStr::from_ptr(right) };

    let sl = csl.to_str().unwrap();
    let sr = csr.to_str().unwrap();

    let s = sl.to_owned() + sr;
    let cs = CString::new(s)
        .expect("Expecting the string to be valid, given it was obtained from two valid strings");
    let raw = cs.into_raw();
    raw
}

#[unsafe(no_mangle)]
pub extern "C" fn tl_string_length(l: *const c_char) -> i64 {
    // safety: ToyLang compiler always
    // ensures valid UTF-8 bytes, NUL-terminated
    let cs = unsafe { CStr::from_ptr(l) };
    // safety: unwrap here is justified
    // by the above
    let s = cs.to_str().unwrap();
    let count = s.chars().count() as i64;
    count
}

#[unsafe(no_mangle)]
pub extern "C" fn tl_string_index(l: *const c_char, i: i64) -> *mut c_char {
    // safety: ToyLang compiler always
    // ensures valid UTF-8 bytes, NUL-terminated
    let cs = unsafe { CStr::from_ptr(l) };
    // safety: unwrap here is justified
    // by the above
    let s = cs.to_str().unwrap();
    let c = s.chars().nth(i as usize);
    match c {
        None => {
            eprintln!("error: index {i} not accessible for the provided string");
            std::process::exit(1);
        }
        Some(r) => {
            let mut buf = [0u8; 4];
            let cstring = CString::new(r.encode_utf8(&mut buf) as &str).unwrap();

            let ptr: *mut c_char = cstring.into_raw();
            ptr
        }
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn tl_string_slice(l: *const c_char, from: i64, to: i64) -> *mut c_char {
    // safety: ToyLang compiler always
    // ensures valid UTF-8 bytes, NUL-terminated
    let cs = unsafe { CStr::from_ptr(l) };
    // safety: unwrap here is justified
    // by the above
    let s = cs.to_str().unwrap();
    let v: Vec<char> = s.chars().collect();
    let c = v.get(from as usize..to as usize);
    match c {
        None => {
            eprintln!("error: slice {from}-{to} not accessible for the provided string");
            std::process::exit(1);
        }
        Some(r) => {
            let st: String = r.iter().collect();
            let cstring = CString::new(st).unwrap();

            let ptr: *mut c_char = cstring.into_raw();
            ptr
        }
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn tl_div(a: f64, b: f64) -> f64 {
    if b == 0.0 {
        eprintln!("error: Division by zero");
        std::process::exit(1);
    }
    a / b
}

#[unsafe(no_mangle)]
pub extern "C" fn tl_print_float(f: f64) {
    println!("{:?}", f);
}

#[unsafe(no_mangle)]
pub extern "C" fn tl_floordiv_int(i: i64, m: i64) -> i64 {
    if m == 0 {
        eprintln!("error: Floor division by zero");
        std::process::exit(1);
    }
    Integer::div_floor(&i, &m)
}

#[unsafe(no_mangle)]
pub extern "C" fn tl_floordiv_float(i: f64, m: f64) -> f64 {
    if m == 0.0 {
        eprintln!("error: Floor division by zero");
        std::process::exit(1);
    }
    let res = i.div(m);
    res.floor()
}

#[unsafe(no_mangle)]
pub extern "C" fn tl_mod_int(i: i64, m: i64) -> i64 {
    if m == 0 {
        eprintln!("error: Modulo by zero");
        std::process::exit(1);
    }
    Integer::mod_floor(&i, &m)
}

#[unsafe(no_mangle)]
pub extern "C" fn tl_mod_float(i: f64, m: f64) -> f64 {
    if m == 0.0 {
        eprintln!("error: Modulo by zero");
        std::process::exit(1);
    }

    i - m * (i / m).floor()
}

#[unsafe(no_mangle)]
pub extern "C" fn tl_pow_int(i: i64, m: i64) -> i64 {
    if m < 0 {
        eprintln!("error: Use of negative exponent");
        std::process::exit(1);
    }

    match m {
        0 => 1,
        _ => i.wrapping_mul(tl_pow_int(i, m - 1)),
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn tl_pow_float(i: f64, m: f64) -> f64 {
    if m < 0.0 && i == 0.0 {
        eprintln!("error: Use of negative exponent with base 0");
        std::process::exit(1);
    }

    i.powf(m)
}
