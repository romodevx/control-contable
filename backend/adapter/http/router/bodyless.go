package router

import (
	"errors"
	"fmt"
	"io"
	"net/http"

	"github.com/getkin/kin-openapi/openapi3"

	"github.com/romodevx/control-contable/backend/adapter/http/httperr"
	"github.com/romodevx/control-contable/backend/internal/platform/apperr"
)

// errBodyNotAccepted is the cause of a 400 for a body sent to a bodyless operation.
var errBodyNotAccepted = errors.New("router: the operation accepts no request body")

// bodylessOperations checks that every id is a declared operation without a
// requestBody and returns them as a set.
func bodylessOperations(spec *openapi3.T, ids []string) (map[string]bool, error) {
	ops := map[string]*openapi3.Operation{}
	for _, item := range spec.Paths.Map() {
		for _, op := range item.Operations() {
			ops[op.OperationID] = op
		}
	}
	set := make(map[string]bool, len(ids))
	for _, id := range ids {
		op, ok := ops[id]
		if !ok {
			return nil, fmt.Errorf("bodyless operation %q is not in the contract", id)
		}
		if op.RequestBody != nil {
			return nil, fmt.Errorf("bodyless operation %q declares a request body", id)
		}
		set[id] = true
	}
	return set, nil
}

// refuseBody answers validation_failed (field "body") when the request carries
// any byte of body. It wraps validate, so it runs after the flag gate, the client
// limiter, authentication and the user limiter (an anonymous caller gets 401, not
// 400) and before parameter and header validation. It reads at most one byte: O(1).
func refuseBody(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Body != nil && r.Body != http.NoBody {
			var probe [1]byte
			n, err := io.ReadFull(r.Body, probe[:])
			if n > 0 || (err != nil && !errors.Is(err, io.EOF)) {
				field := apperr.FieldError{Field: "body", Code: "not_accepted", Message: "This operation accepts no request body."}
				_ = httperr.Write(w, r, apperr.Mapper{}, invalid(errBodyNotAccepted, []apperr.FieldError{field}))
				return
			}
		}
		next.ServeHTTP(w, r)
	})
}
