#define PERL_NO_GET_CONTEXT
#include "EXTERN.h"
#include "perl.h"
#include "XSUB.h"

/* Returns the object a reference points to, and croaks unless it is an
 * instance of a class made with perl's class feature. */
static SV *
S_class_object(pTHX_ SV *ref)
{
    SV *object;
    HV *stash;

    if (!SvROK(ref) || SvTYPE(object = SvRV(ref)) != SVt_PVOBJ)
        croak("Expected a reference to an object of a core class");
    stash = SvSTASH(object);
    if (!stash || !HvSTASH_IS_CLASS(stash))
        croak("Expected an object blessed into a core class");
    return object;
}

/* Fills names[] with the pad name of each field slot of the object.
 * Each class only lists the fields it declares itself, so this walks the
 * :isa chain, and places every name at the slot index that perl stored
 * with it. */
static void
S_slot_padnames(pTHX_ SV *object, PADNAME **names)
{
    SSize_t maxfield = ObjectMAXFIELD(object);
    HV *stash;

    for (stash = SvSTASH(object); stash; stash = HvAUX(stash)->xhv_class_superclass) {
        PADNAMELIST *fields = HvAUX(stash)->xhv_class_fields;
        SSize_t i;

        if (!fields)
            continue;
        for (i = 0; i <= PadnamelistMAX(fields); i++) {
            PADNAME *pn = PadnamelistARRAY(fields)[i];
            PADOFFSET fieldix = PadnameFIELDINFO(pn)->fieldix;

            if ((SSize_t)fieldix <= maxfield)
                names[fieldix] = pn;
        }
    }
}

MODULE = Acme::Object::Fields  PACKAGE = Acme::Object::Fields

PROTOTYPES: DISABLE

void
field_names(SV *ref)
  ALIAS:
    field_classes = 1
    field_refs    = 2
  PREINIT:
    SV *object;
    SSize_t maxfield, i;
    PADNAME **names = NULL;
  PPCODE:
    object = S_class_object(aTHX_ ref);
    maxfield = ObjectMAXFIELD(object);
    if (maxfield < 0 || !ObjectFIELDS(object))
        XSRETURN_EMPTY;
    if (ix != 2) {
        Newxz(names, maxfield + 1, PADNAME *);
        SAVEFREEPV(names);
        S_slot_padnames(aTHX_ object, names);
    }
    EXTEND(SP, maxfield + 1);
    for (i = 0; i <= maxfield; i++) {
        SV *field = ObjectFIELDS(object)[i];
        PADNAME *pn = names ? names[i] : NULL;

        if (ix == 2)
            PUSHs(field ? sv_2mortal(newRV_inc(field)) : &PL_sv_undef);
        else if (!pn)
            PUSHs(&PL_sv_undef);
        else if (ix == 1)
            PUSHs(sv_2mortal(newSVhek(HvNAME_HEK(PadnameFIELDINFO(pn)->fieldstash))));
        else
            PUSHs(newSVpvn_flags(PadnamePV(pn), PadnameLEN(pn),
                                 SVs_TEMP | (PadnameUTF8(pn) ? SVf_UTF8 : 0)));
    }
