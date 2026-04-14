///|
test "parse atoms" {
  inspect(parse("123"), content="123")
  inspect(parse("-123"), content="-123")
  inspect(parse("123.456"), content="123.456")
  inspect(parse("\"hello\""), content="\"hello\"")
  inspect(parse("hello"), content="hello")
  inspect(parse("#t"), content="#t")
  inspect(parse("#f"), content="#f")
  inspect(parse("#\\a"), content="#\\a")
}

///|
test "parse list" {
  let src = "(1 2 3)"
  inspect(parse(src), content="(1 2 3)")
  match parse(src) {
    List([Int(1), Int(2), Int(3)]) => ()
    _ => fail("Expected list of ints")
  }
}

///|
test "parse nested list" {
  let src = "(1 (2 3) 4)"
  inspect(parse(src), content="(1 (2 3) 4)")
}

///|
test "parse comments" {
  let src =
    #|; this is a comment
    #|(1 2 ; inside comment
    #|3)
  inspect(parse(src), content="(1 2 3)")
  let src2 = "(1 #; 2 3)"
  inspect(parse(src2), content="(1 3)")
  let src3 = "(1 #;(2 3) 4)"
  inspect(parse(src3), content="(1 4)")
}

///|
test "parse many" {
  let src = "1 2 3"
  let result = parse_many(src)
  assert_eq(result.length(), 3)
  assert_eq(result[0], Int(1))
  assert_eq(result[1], Int(2))
  assert_eq(result[2], Int(3))
}

///|
test "roundtrip primitives" {
  let i = 42
  assert_eq(from_sexp(to_sexp(i)), i)
  let d = 3.14
  assert_eq(from_sexp(to_sexp(d)), d)
  let s = "hello"
  assert_eq(from_sexp(to_sexp(s)), s)
  let b = true
  assert_eq(from_sexp(to_sexp(b)), b)
  let c = 'x'
  assert_eq(from_sexp(to_sexp(c)), c)
}

///|
test "roundtrip collections" {
  let arr = [1, 2, 3]
  assert_eq(from_sexp(to_sexp(arr)), arr)
  let tuple = (1, "a")
  assert_eq(from_sexp(to_sexp(tuple)), tuple)
  let map = { "a": 1, "b": 2 }
  let restored : Map[String, Int] = from_sexp(to_sexp(map))
  assert_eq(restored["a"], 1)
  assert_eq(restored["b"], 2)
}

///|
struct TestUser {
  name : String
  age : Int
  scores : Array[Int]
} derive(Debug, Eq)

///|
impl ToSexp for TestUser with to_sexp(self) {
  List([
    Symbol(Symbol::new("user")),
    List([
      List([Symbol(Symbol::new("name")), String(self.name)]),
      List([Symbol(Symbol::new("age")), Int(self.age)]),
      List([Symbol(Symbol::new("scores")), to_sexp(self.scores)]),
    ]),
  ])
}

///|
impl FromSexp for TestUser with from_sexp(sexp, path) {
  match sexp {
    List([Symbol(tag), List(fields)]) => {
      if tag != Symbol::new("user") {
        raise SexpError("Expected 'user' tag", path)
      }
      let path = path.add_string_key("user")
      guard fields.length() == 3 else {
        raise SexpError("Expected 3 field entries", path)
      }

      // Parse Name
      let name = match fields[0] {
        List([Symbol(k), v]) if k == Symbol::new("name") =>
          FromSexp::from_sexp(v, path.add_index(0).add_key(k))
        _ => raise SexpError("Expected name field", path.add_index(0))
      }

      // Parse Age
      let age = match fields[1] {
        List([Symbol(k), v]) if k == Symbol::new("age") =>
          FromSexp::from_sexp(v, path.add_index(1).add_key(k))
        _ => raise SexpError("Expected age field", path.add_index(1))
      }

      // Parse Scores
      let scores = match fields[2] {
        List([Symbol(k), v]) if k == Symbol::new("scores") =>
          FromSexp::from_sexp(v, path.add_index(2).add_key(k))
        _ => raise SexpError("Expected scores field", path.add_index(2))
      }
      { name, age, scores }
    }
    _ => raise SexpError("Invalid User sexp format", path)
  }
}

///|
test "custom struct roundtrip" {
  let user : TestUser = { name: "Alice", age: 30, scores: [10, 20, 30] }
  let sexp = to_sexp(user)
  inspect(
    sexp,
    content="(user ((name \"Alice\") (age 30) (scores (10 20 30))))",
  )
  let restored : TestUser = from_sexp(sexp)
  @debug.assert_eq(restored, user)
}

///|
test "error path reporting" {
  let bad_sexp = Sexp::List([
    Symbol(Symbol::new("user")),
    List([
      List([Symbol(Symbol::new("name")), String("Bob")]),
      List([Symbol(Symbol::new("age")), String("not-int")]), // Error here
      List([Symbol(Symbol::new("scores")), List([])]),
    ]),
  ])
  let result : Result[TestUser, _] = try? from_sexp(bad_sexp)
  match result {
    Err(SexpError(_, path)) => inspect(path, content="user[1].age")
    _ => fail("Expected error")
  }
}

///|
test "test specialized FromSexp implementations for Map with Symbol keys" {
  (
    try? from_sexp(List([List([Symbol(Symbol::new("key1")), Int(42)])])) :
    Result[Map[Symbol, String], _])
  |> inspect(
    content="Err(SexpError at key1: String::from_sexp: Expected String)",
  )
  (
    try? from_sexp(List([List([String("key1"), Int(42)])])) :
    Result[Map[String, String], _])
  |> inspect(
    content="Err(SexpError at [0][1]: String::from_sexp: Expected String)",
  )
}

///|
test "lexer coverage" {
  // Unicode escapes & Newlines
  let s_uni = parse("\"\\u0041\"")
  assert_eq(s_uni, String("A"))
  let s_nl = parse("\"\n\"")
  assert_eq(s_nl, String("\n"))

  // Multiline Sexp for line counting
  let multi = parse("\n(1\n2)")
  let expected = Sexp::List([Int(1), Int(2)])
  assert_eq(multi, expected)
}

///|
test "additional parser errors" {
  // Unexpected )
  debug_inspect(
    try? parse(")"),
    content=(
      #|Err(ParseError("Unexpected ')'"))
    ),
  )

  // Error inside list
  debug_inspect(
    try? parse("( 12.34.56 )"),
    content=(
      #|Err(ParseError("Invalid number literal at line 1, column 9"))
    ),
  )
}

///|
test "primitive and collection types coverage" {
  // Double from Int
  let d : Double = from_sexp(Int(42))
  assert_eq(d, 42.0)

  // Unit
  let u : Unit = from_sexp(List([]))
  assert_eq(u, ())
  // Unit to_sexp
  let sx_u = to_sexp(())
  assert_eq(sx_u, List([]))

  // Unit error
  inspect(
    try? (from_sexp(List([Int(1)])) : Unit),
    content="Err(SexpError at : Unit::from_sexp: Expected empty list)",
  )

  // Symbol
  inspect(
    try? (from_sexp(Int(1)) : Symbol),
    content="Err(SexpError at : Symbol::from_sexp: Expected Symbol)",
  )

  // Symbol Hash coverage (implicit via Map)
  let m_sym : Map[Symbol, Int] = Map::from_array([(Symbol::new("a"), 1)])
  assert_eq(m_sym[Symbol::new("a")], 1)
  // Symbol to_sexp
  assert_eq(to_sexp(Symbol::new("foo")), Symbol(Symbol::new("foo")))

  // Char
  inspect(
    try? (from_sexp(Int(1)) : Char),
    content="Err(SexpError at : Char::from_sexp: Expected Char)",
  )

  // Bool
  inspect(
    try? (from_sexp(Int(1)) : Bool),
    content="Err(SexpError at : Bool::from_sexp: Expected Bool)",
  )

  // Array error
  inspect(
    try? (from_sexp(Int(1)) : Array[Int]),
    content="Err(SexpError at : Array::from_sexp: Expected List)",
  )

  // Tuple expected length 2
  inspect(
    try? (from_sexp(List([Int(1)])) : (Int, Int)),
    content="Err(SexpError at : Tuple::from_sexp: Expected List of length 2)",
  )

  // Map expected list
  inspect(
    try? (from_sexp(Int(1)) : Map[String, Int]),
    content="Err(SexpError at : Map::from_sexp: Expected List)",
  )

  // Map entry invalid
  inspect(
    try? (from_sexp(List([Int(1)])) : Map[String, Int]),
    content="Err(SexpError at [0]: Map::from_sexp: Expected List of length 2 for entry)",
  )
}

///|
test "extended lexer invalid cases" {
  // Invalid unicode in string
  debug_inspect(
    try? parse("\"\\u123z\""),
    content=(
      #|Err(ParseError("Invalid unicode character literal at line 1, column 3"))
    ),
  )

  // Surrogate unicode in string (might fail to char)
  // Note: Behavior depends on platform, but worth testing coverage path
  let _ = try? parse("\"\\uD800\"")

  // Char literal unicode
  let c_uni = parse("#\\u0041")
  assert_eq(c_uni, Sexp::Char('A'))

  // Char literal invalid at EOF
  debug_inspect(
    try? parse("#\\"),
    content=(
      #|Err(ParseError("Invalid character literal at end of input at line 1, column 3"))
    ),
  )

  // Hash invalid at EOF
  debug_inspect(
    try? parse("#"),
    content=(
      #|Err(ParseError("Invalid token at end of input at line 1, column 2"))
    ),
  )

  // Invalid hash token
  debug_inspect(
    try? parse("#x"),
    content=(
      #|Err(ParseError("Invalid token after '#' at line 1, column 3"))
    ),
  )

  // Number: Minus symbol
  let s_minus = parse("-")
  assert_eq(s_minus, Sexp::Symbol(Symbol::new("-")))

  // Number: Check double/int overflow or invalid format if possible
  // Huge number might parse as double or error
  // Just ensure it doesn't crash
  let _ = try? parse("1e1000")
  let _ = try? parse("9999999999999999999999999")

  // Scientific notation validation
  assert_eq(parse("1.23e2"), Sexp::Double(123.0))
  assert_eq(parse("1E2"), Sexp::Double(100.0))
  assert_eq(parse("1.23e-2"), Sexp::Double(0.0123))
  assert_eq(parse("-1.23E+2"), Sexp::Double(-123.0))

  // Coverage: Double exponent
  debug_inspect(
    try? parse("1e5e2"),
    content=(
      #|Err(ParseError("Invalid number literal at line 1, column 5"))
    ),
  )

  // Coverage: Invalid char in number
  debug_inspect(
    try? parse("123z"),
    content=(
      #|Err(ParseError("Invalid number literal at line 1, column 5"))
    ),
  )

  // Coverage: Plus sign
  assert_eq(parse("+"), Sexp::Symbol(Symbol::new("+")))
  assert_eq(parse("+42"), Sexp::Int(42))
  assert_eq(parse("+1.2"), Sexp::Double(1.2))
}

///|
test "trait impls for extra numeric types" {
  // Float
  let f : Float = 3.14
  // Direct equality on float might be tricky due to precision, but here roundtrip should exact
  let f2 : Float = from_sexp(to_sexp(f))
  assert_eq(f, f2)

  // Float from Int
  let f_int : Float = from_sexp(Int(42))
  assert_eq(f_int, 42.0)

  // Sexp identity
  let val_sexp = Sexp::Int(123)
  assert_eq(to_sexp(val_sexp), val_sexp)
  let val_sexp2 : Sexp = from_sexp(val_sexp)
  assert_eq(val_sexp2, val_sexp)
}

///|
test "trait impls errors" {
  // UInt error
  let r_uint : Result[UInt, _] = try? from_sexp(Int(1))
  inspect(
    r_uint,
    content="Err(SexpError at : UInt::from_sexp: Expected number in string representation)",
  )
  let r_uint2 : Result[UInt, _] = try? from_sexp(String("abc"))
  inspect(
    r_uint2,
    content="Err(SexpError at : UInt::from_sexp: UInt parsing failure invalid syntax)",
  )

  // Int64 error
  let r_i64 : Result[Int64, _] = try? from_sexp(Int(1))
  inspect(
    r_i64,
    content="Err(SexpError at : Int64::from_sexp: Expected number in string representation)",
  )
  let r_i64_2 : Result[Int64, _] = try? from_sexp(String("abc"))
  inspect(
    r_i64_2,
    content="Err(SexpError at : Int64::from_sexp: Int64 parsing failure invalid syntax)",
  )

  // UInt64 error
  let r_u64 : Result[UInt64, _] = try? from_sexp(Int(1))
  inspect(
    r_u64,
    content="Err(SexpError at : UInt64::from_sexp: Expected number in string representation)",
  )
  let r_u64_2 : Result[UInt64, _] = try? from_sexp(String("abc"))
  inspect(
    r_u64_2,
    content="Err(SexpError at : UInt64::from_sexp: UInt64 parsing failure invalid syntax)",
  )
}

///|
test "more trait coverage" {
  // Float from invalid
  let r_f : Result[Float, _] = try? from_sexp(String("bad"))
  inspect(r_f, content="Err(SexpError at : Float::from_sexp: Expected Double)")

  // Explicit to_string checks since we implemented them as Strings but test above used roundtrip
  // (which passed because from_sexp parses String)

  // UInt
  assert_eq(to_sexp(123U), Sexp::String("123"))

  // Int64
  assert_eq(to_sexp(123L), Sexp::String("123"))

  // UInt64
  assert_eq(to_sexp(123UL), Sexp::String("123"))
}

///|
test "more lexer escapes" {
  // String: Escaped newline
  let s_esc_nl = parse("\"\\n\"")
  assert_eq(s_esc_nl, String("\n"))

  // String: Backslash at EOF
  debug_inspect(
    try? parse("\"\\"),
    content=(
      #|Err(ParseError("Unterminated string literal at line 1, column 2"))
    ),
  )

  // String: Tab escape
  let s_tab = parse("\"\\t\"")
  assert_eq(s_tab, String("\t"))

  // String: Other escapes
  assert_eq(parse("\"\\r\""), String("\r"))
  assert_eq(parse("\"\\b\""), String("\b"))
  assert_eq(parse("\"\\f\""), String("\f"))
  assert_eq(parse("\"\\\"\""), String("\""))
  assert_eq(parse("\"\\\\\""), String("\\"))

  // String: Invalid escape
  debug_inspect(
    try? parse("\"\\z\""),
    content=(
      #|Err(ParseError("Invalid escape sequence in string literal at line 1, column 3"))
    ),
  )

  // Number: invalid multiple dots
  debug_inspect(
    try? parse("1.2.3"),
    content=(
      #|Err(ParseError("Invalid number literal at line 1, column 5"))
    ),
  )

  // Number: leading minus then dot (might be invalid double)
  // If `-.` is parsed by read_number, it produces string "-." passed to parse_double
  debug_inspect(
    try? parse("-."),
    content=(
      #|Err(ParseError("Invalid double literal at line 1, column 3"))
    ),
  )
}

///|
test "read_char constants" {
  assert_eq(parse("#\\space"), Char(' '))
  assert_eq(parse("#\\tab"), Char('\t'))
  assert_eq(parse("#\\newline"), Char('\n'))
  assert_eq(parse("#\\return"), Char('\r'))
  assert_eq(parse("#\\backspace"), Char('\b'))
  assert_eq(parse("#\\nul"), Char('\u0000'))
  assert_eq(parse("#\\s"), Char('s'))
  assert_eq(parse("#\\\n"), Char('\n'))
  debug_inspect(
    try? parse("#\\foo"),
    content=(
      #|Err(ParseError("Invalid character literal at line 1, column 4"))
    ),
  )
}

///|
test "fixed array" {
  let arr : FixedArray[Int] = [1, 2, 3]
  inspect(to_sexp(arr), content="(1 2 3)")
  let parsed : FixedArray[Int] = from_sexp(parse("(1 2 3)"))
  inspect(parsed, content="[1, 2, 3]")
  // Error case
  let err : Result[FixedArray[Int], _] = try? from_sexp(parse("1"))
  inspect(err, content="Err(SexpError at : Array::from_sexp: Expected List)")
}

///|
test "array view" {
  let arr = [1, 2, 3]
  let view = arr[:]
  inspect(to_sexp(view), content="(1 2 3)")
}

///|
test "string view" {
  let s = "hello"
  let view = s[:]
  inspect(to_sexp(view), content="\"hello\"")
  let parsed : StringView = from_sexp(parse("\"hello\""))
  inspect(parsed, content="hello")
  // Error case
  let err : Result[StringView, _] = try? from_sexp(parse("1"))
  inspect(err, content="Err(SexpError at : String::from_sexp: Expected String)")
}

///|
test "option" {
  let some : Int? = Some(42)
  let none : Int? = None
  inspect(to_sexp(some), content="(42)")
  inspect(to_sexp(none), content="()")
  let parsed_some : Int? = from_sexp(parse("(42)"))
  inspect(parsed_some, content="Some(42)")
  let parsed_none : Int? = from_sexp(parse("()"))
  inspect(parsed_none, content="None")

  // Error cases
  let err1 : Result[Int?, _] = try? from_sexp(parse("(1 2)"))
  inspect(
    err1,
    content="Err(SexpError at : Option::from_sexp: Expected List of length 0 or 1)",
  )
}

///|
test "result" {
  let ok : Result[Int, String] = Ok(42)
  let err : Result[Int, String] = Err("oops")
  inspect(to_sexp(ok), content="(ok 42)")
  inspect(to_sexp(err), content="(err \"oops\")")
  let parsed_ok : Result[Int, String] = from_sexp(parse("(ok 42)"))
  inspect(parsed_ok, content="Ok(42)")
  let parsed_err : Result[Int, String] = from_sexp(parse("(err \"oops\")"))
  inspect(parsed_err, content="Err(\"oops\")")

  // Error cases
  let err_1 : Result[Result[Int, String], SexpError] = try? from_sexp(
    try! parse("(Foo 42)"),
  )
  inspect(
    err_1,
    content="Err(SexpError at [0]: Result::from_sexp: Expected 'ok' or 'err' tag)",
  )
}

///|
test "extended parser errors" {
  // Unexpected EOF
  debug_inspect(
    try? parse("(1"),
    content=(
      #|Err(ParseError("Unexpected end of input"))
    ),
  )
}

///|
test "extended type errors" {
  // Double from invalid type
  inspect(
    try? (from_sexp(String("s")) : Double),
    content="Err(SexpError at : Double::from_sexp: Expected Double)",
  )
}

///|
test "result errors extended" {
  // Result error: list length != 2
  let err_len : Result[Result[Int, String], _] = try? from_sexp(parse("(ok)"))
  inspect(
    err_len,
    content="Err(SexpError at : Result::from_sexp: Expected List of length 2)",
  )

  // Result error: tag is not symbol
  let err_tag : Result[Result[Int, String], _] = try? from_sexp(parse("(1 2)"))
  inspect(
    err_tag,
    content="Err(SexpError at [0]: Result::from_sexp: Expected Symbol tag)",
  )
}

///|
test "bytes and bytesview" {
  let b = b"hello world"
  // ToSexp for Bytes
  inspect(to_sexp(b), content="\"hello world\"")

  // FromSexp for Bytes
  let parsed : Bytes = from_sexp(parse("\"hello world\""))
  inspect(parsed, content="b\"hello world\"")

  // BytesView
  let bv : BytesView = b[:]
  inspect(to_sexp(bv), content="\"hello world\"")
  let parsed_bv : BytesView = from_sexp(parse("\"hello world\""))
  inspect(Bytes::from_iter(parsed_bv.iter()), content="b\"hello world\"")

  // Hex encoding
  let b_hex = b"\x00\xff"
  inspect(to_sexp(b_hex), content="\"\\\\x00\\\\xff\"")
  let parsed_hex : Bytes = from_sexp(parse("\"\\\\x00\\\\xff\""))
  inspect(parsed_hex, content="b\"\\x00\\xff\"")

  // Mixed
  let b_mixed = b"A\x00B"
  inspect(to_sexp(b_mixed), content="\"A\\\\x00B\"")

  // Errors
  // \z is rejected by parser, so we can't test from_sexp with it via parse unless we construct Sexp manually
  let err_parser : Result[Sexp, _] = Ok(parse("\"\\z\"")) catch { e => Err(e) }
  debug_inspect(
    err_parser,
    content="Err(ParseError(\"Invalid escape sequence in string literal at line 1, column 3\"))",
  )

  // Test from_sexp validation of invalid chars in the string content
  let err_esc_bs : Result[Bytes, _] = Ok(from_sexp(parse("\"\\\\\""))) catch {
    e => Err(e)
  }
  inspect(
    err_esc_bs,
    content="Err(SexpError at : Bytes::from_sexp: Invalid escape sequence)",
  )
  let err_esc_quote : Result[Bytes, _] = Ok(from_sexp(parse("\"\\\"\""))) catch {
    e => Err(e)
  }
  inspect(
    err_esc_quote,
    content="Err(SexpError at : Bytes::from_sexp: Invalid escape sequence)",
  )
  let err_type : Result[Bytes, _] = Ok(from_sexp(Int(1))) catch { e => Err(e) }
  inspect(
    err_type,
    content="Err(SexpError at : Bytes::from_sexp: Expected string)",
  )

  // Invalid byte sequence
  let err_byte : Result[Bytes, _] = Ok(from_sexp(parse("\"\\u0000\""))) catch {
    e => Err(e)
  }
  inspect(
    err_byte,
    content="Err(SexpError at : Bytes::from_sexp: Invalid byte sequence)",
  )
}
