package contentdigest

import (
	"testing"
)

func TestJSON(t *testing.T) {
	got, err := JSON(struct {
		Name string `json:"name"`
	}{Name: "catalog"})
	if err != nil {
		t.Fatal(err)
	}
	const want = "7526f0bfc8875462b74f1e1e34884a64aaf23d15cc02f2c1e3a1cafcade56396"
	if got != want {
		t.Fatalf("JSON() = %q, want %q", got, want)
	}
}
