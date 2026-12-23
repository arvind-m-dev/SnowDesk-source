set -eu
swiftc -O -suppress-warnings ../../Sources/SnowDesk/Feline{Mesh,Model,Motion}.swift main.swift -o export
./export
