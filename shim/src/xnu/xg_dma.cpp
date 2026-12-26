/*
 * XeGfx dma area, IOKit side: PCI config reads of a device XeGfx does not own, and the system IOMMU state.
 * <wtl> project: xegfx | author: watchthelight </wtl>
 */
#include <IOKit/IOLib.h>
#include <IOKit/IOService.h>
#include <IOKit/IOMapper.h>
#include <IOKit/IOMemoryDescriptor.h>
#include <IOKit/IOPlatformExpert.h>
#include <IOKit/pci/IOPCIDevice.h>
#include <sys/errno.h>

#include "xg_dma.h"
#include "xg_dmar.h"

#pragma clang diagnostic ignored "-Wdeprecated-declarations"	/* IOPCIDevice: there is no in-kernel successor */

/*
 * Reads go through the IOPCIDevice that IOPCIFamily already published, never through CF8/CFC, so they take the
 * family's config lock. Nothing is matched or claimed: a later terminate would reset the iGPU (Legion I-093).
 */
extern "C" int
xg_dma_xnu_cfg_read32(unsigned int bus, unsigned int slot, unsigned int func, unsigned int off, unsigned int *val)
{
	OSDictionary *match;
	OSIterator *it;
	OSObject *obj;
	int error = ENOENT;

	if (off > 0xffc || (off & 3) != 0 || val == nullptr)
		return EINVAL;
	match = IOService::serviceMatching("IOPCIDevice");
	if (match == nullptr)
		return ENOMEM;
	it = IOService::getMatchingServices(match);
	match->release();
	if (it == nullptr)
		return ENOENT;
	while ((obj = it->getNextObject()) != nullptr) {
		IOPCIDevice *pci = OSDynamicCast(IOPCIDevice, obj);

		if (pci == nullptr || pci->getBusNumber() != bus || pci->getDeviceNumber() != slot ||
		    pci->getFunctionNumber() != func)
			continue;
		*val = (off < 0x100) ? pci->configRead32((UInt8)off) : pci->extendedConfigRead32(off);
		error = 0;
		break;
	}
	it->release();
	return error;
}

/*
 * A system mapper says nothing about the iGPU: AppleVTD leaves a unit that covers only the iGPU untranslated (xg_dmar.h). So find the unit and ask
 * the hardware. AppleVTD set its units up before any PCI device was published. The platform expert answers "ACPI Tables" only inside the kernel.
 */
extern "C" int
xg_dma_xnu_remapped(unsigned int bus, unsigned int slot, unsigned int func, unsigned long long *unit, unsigned int *gsts)
{
	IOPlatformExpert *pe = IOService::getPlatform();
	OSObject *o = pe ? pe->copyProperty("ACPI Tables") : nullptr;
	OSDictionary *tables = OSDynamicCast(OSDictionary, o);
	OSData *d = tables ? OSDynamicCast(OSData, tables->getObject("DMAR")) : nullptr;
	int kind = d ? xg_dmar_unit((const unsigned char *)d->getBytesNoCopy(), d->getLength(), bus, slot, func, unit) : XG_DMAR_NONE, rc = -1;

	OSSafeReleaseNULL(o);
	if (kind == XG_DMAR_NONE || (*unit & PAGE_MASK) != 0)
		return -1;
	if (IOMemoryDescriptor *md = IOMemoryDescriptor::withAddressRange(*unit, PAGE_SIZE, kIODirectionInOut | kIOMemoryTypePhysical64 |
	    kIOMemoryMapperNone, nullptr)) {
		if (IOMemoryMap *map = md->createMappingInTask(kernel_task, 0, kIOMapAnywhere | kIOMapReadOnly | kIOMapInhibitCache)) {
			*gsts = *(volatile unsigned int *)(map->getVirtualAddress() + XG_DMAR_GSTS);
			rc = xg_dmar_translating(*gsts);
			map->release();
		}
		md->release();
	}
	return rc;
}

/* IOMapper::gSystem is 0 (no mapper), 1 (unknown), 2 (one is coming) or a live AppleVTD mapper. */
extern "C" int
xg_dma_xnu_iommu_state(void)
{
	uintptr_t m = (uintptr_t)IOMapper::gSystem;

	if (m == 0)
		return XG_DMA_IOMMU_NONE;
	if (m == 1)
		return XG_DMA_IOMMU_UNKNOWN;
	return XG_DMA_IOMMU_ACTIVE;
}
