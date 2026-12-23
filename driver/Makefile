ifneq ($(KERNELRELEASE),)
obj-m := sbpipe.o sbpipe_buggy.o
else
KDIR ?= /lib/modules/$(shell uname -r)/build
.PHONY: all clean
all:
	@set -eu; tmp=$$(mktemp -d); trap 'rm -rf "$$tmp"' EXIT; \
	cp Makefile sbpipe.c sbpipe_buggy.c "$$tmp"; \
	$(MAKE) -C "$(KDIR)" M="$$tmp" W=1 modules; \
	cp "$$tmp/sbpipe.ko" "$$tmp/sbpipe_buggy.ko" .
clean:
	$(RM) sbpipe.ko sbpipe_buggy.ko
endif
