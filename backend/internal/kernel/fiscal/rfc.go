package fiscal

import (
	"strings"

	"golang.org/x/text/unicode/norm"
)

const rfcAlphabet = "0123456789ABCDEFGHIJKLMN&OPQRSTUVWXYZ Ñ"

// ValidateRFC reports whether raw has a supported Mexican RFC shape and
// calendar date, and whether its SAT modulo-11 check digit matches. A digit
// mismatch is valid with a warning, per ADR-0006.
func ValidateRFC(raw string) (valid, checkDigitMatches bool) {
	_, valid, checkDigitMatches = NormalizeRFC(raw)
	return valid, checkDigitMatches
}

// NormalizeRFC trims and NFC-normalizes raw, uppercases ASCII letters and ñ,
// and reports shape/date validity separately from the advisory check digit.
func NormalizeRFC(raw string) (normalized string, valid, checkDigitMatches bool) {
	value := strings.Map(upperRFCRune, norm.NFC.String(strings.TrimSpace(raw)))
	runes := []rune(value)
	if len(runes) != 12 && len(runes) != 13 {
		return "", false, false
	}
	nameLength := 3
	if len(runes) == 13 {
		nameLength = 4
	}
	dateEnd := nameLength + 6
	for _, char := range runes[:nameLength] {
		if !isRFCNameRune(char) {
			return "", false, false
		}
	}
	for _, char := range runes[nameLength:dateEnd] {
		if !isRFCDigit(char) {
			return "", false, false
		}
	}
	for _, char := range runes[dateEnd : len(runes)-1] {
		if !isRFCHomoclave(char) {
			return "", false, false
		}
	}
	if !isRFCCheckDigit(runes[len(runes)-1]) || !validRFCDate(runes[nameLength:dateEnd]) {
		return "", false, false
	}
	return value, true, runes[len(runes)-1] == rfcCheckDigit(runes[:len(runes)-1])
}

func upperRFCRune(char rune) rune {
	if char >= 'a' && char <= 'z' {
		return char - 'a' + 'A'
	}
	if char == 'ñ' {
		return 'Ñ'
	}
	return char
}

func isRFCNameRune(char rune) bool { return char >= 'A' && char <= 'Z' || char == 'Ñ' || char == '&' }
func isRFCDigit(char rune) bool    { return char >= '0' && char <= '9' }
func isRFCHomoclave(char rune) bool {
	return isRFCNameRune(char) && char != 'Ñ' && char != '&' || isRFCDigit(char)
}
func isRFCCheckDigit(char rune) bool { return isRFCDigit(char) || char == 'A' }

func validRFCDate(raw []rune) bool {
	if len(raw) != 6 {
		return false
	}
	value := string(raw)
	return validDateParts(value)
}

func validDateParts(raw string) bool {
	month := int(raw[2]-'0')*10 + int(raw[3]-'0')
	day := int(raw[4]-'0')*10 + int(raw[5]-'0')
	if month < 1 || month > 12 || day < 1 {
		return false
	}
	days := [...]int{31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31}
	year := int(raw[0]-'0')*10 + int(raw[1]-'0')
	if month == 2 && year%4 == 0 {
		days[1]++
	}
	return day <= days[month-1]
}

func rfcCheckDigit(chars []rune) rune {
	padded := strings.Repeat(" ", 12-len(chars)) + string(chars)
	sum := 0
	for index, char := range []rune(padded) {
		value := strings.IndexRune(rfcAlphabet, char)
		if value < 0 {
			return 0
		}
		sum += value * (13 - index)
	}
	remainder := sum % 11
	digit := 0
	if remainder != 0 {
		digit = 11 - remainder
	}
	if digit == 10 {
		return 'A'
	}
	return rune('0' + digit)
}
