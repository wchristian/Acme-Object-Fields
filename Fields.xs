#define PERL_NO_GET_CONTEXT
#include "EXTERN.h"
#include "perl.h"
#include "XSUB.h"

/* Returns the object a reference points to if it is an instance of a class
 * made with perl's class feature, and NULL otherwise. The class is
 * checked as well, because an SV of this type can be blessed into any
 * package, as Tuple::Munge's tuples are. */
static SV *
S_class_object_or_null(pTHX_ SV *ref)
{
    SV *object;
    HV *stash;

    if (!SvROK(ref) || SvTYPE(object = SvRV(ref)) != SVt_PVOBJ)
        return NULL;
    stash = SvSTASH(object);
    return stash && HvSTASH_IS_CLASS(stash) ? object : NULL;
}

static SV *
S_class_object(pTHX_ SV *ref)
{
    SV *object = S_class_object_or_null(aTHX_ ref);

    if (!object)
        croak("Expected a reference to an object of a core class");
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

static bool
S_is_cop(const OP *o)
{
    OPCODE type = o->op_type == OP_NULL ? (OPCODE)o->op_targ : o->op_type;
    return type == OP_NEXTSTATE || type == OP_DBSTATE;
}

/* Fills cops[] with the statement op that carries the file and line of each
 * field's declaration. Perl compiles the fields of a class into an
 * initfields CV, with one OP_INITFIELD per field, and puts the statement op
 * of the field's default expression right before it. Fields without a
 * default have no statement op, so their entries stay NULL. The walk
 * doesn't descend into OP_INITFIELD, because statement ops inside a default
 * expression belong to that expression, not to the declaration. */
static void
S_find_field_cops(pTHX_ OP *o, const COP **cops, SSize_t maxfield)
{
    OP *kid, *prev = NULL;

    if (!(o->op_flags & OPf_KIDS))
        return;
    for (kid = cUNOPx(o)->op_first; kid; prev = kid, kid = OpSIBLING(kid)) {
        if (kid->op_type == OP_INITFIELD) {
            UV fieldix = cUNOP_AUXx(kid)->op_aux[0].uv;

            if (prev && S_is_cop(prev) && fieldix <= (UV)maxfield)
                cops[fieldix] = (const COP *)prev;
        }
        else
            S_find_field_cops(aTHX_ kid, cops, maxfield);
    }
}

static void
S_slot_cops(pTHX_ SV *object, const COP **cops)
{
    HV *stash;

    for (stash = SvSTASH(object); stash; stash = HvAUX(stash)->xhv_class_superclass) {
        CV *initfields = HvAUX(stash)->xhv_class_initfields_cv;

        if (initfields && !CvISXSUB(initfields) && CvROOT(initfields))
            S_find_field_cops(aTHX_ CvROOT(initfields), cops, ObjectMAXFIELD(object));
    }
}

/* The C functions behind the XSUBs that perl 5.45.6 and later install for
 * :reader and :writer. They are static in perl, so the module's Perl code
 * finds them through the accessors of a probe class and registers them. */
#define MAX_ACCESSOR_XSUBS 8
static XSUBADDR_t accessor_xsubs[MAX_ACCESSOR_XSUBS];
static int accessor_xsub_count;

static bool
S_is_accessor_xsub(XSUBADDR_t xsub)
{
    int i;

    for (i = 0; i < accessor_xsub_count; i++)
        if (accessor_xsubs[i] == xsub)
            return TRUE;
    return FALSE;
}

static const OP *
S_find_methstart(const OP *o)
{
    const OP *kid;

    if (o->op_type == OP_METHSTART)
        return o;
    if (!(o->op_flags & OPf_KIDS))
        return NULL;
    for (kid = cUNOPx(o)->op_first; kid; kid = OpSIBLING(kid)) {
        const OP *found = S_find_methstart(kid);

        if (found)
            return found;
    }
    return NULL;
}

/* Pushes name onto the list of each field slot that cv uses. Every method
 * and ADJUST block starts with an OP_METHSTART, whose aux data lists the
 * fields that the body uses, closures inside it included: a count, the
 * highest slot index, then a pair of pad index and slot index per field.
 * The pad names can't serve here, because the :reader methods of perl 5.40
 * to 5.44 have a plain pad name for their field. Accessor XSUBs have no
 * ops, and keep their slot index in CvXSUBANY. */
static void
S_add_cv_to_slots(pTHX_ CV *cv, SV *name, AV **slots, SSize_t maxfield)
{
    const OP *methstart;
    UNOP_AUX_item *aux;
    UV i;

    if (CvISXSUB(cv)) {
        if (S_is_accessor_xsub(CvXSUB(cv)) && CvXSUBANY(cv).any_ssize >= 0
            && CvXSUBANY(cv).any_ssize <= maxfield)
            av_push(slots[CvXSUBANY(cv).any_ssize], SvREFCNT_inc_simple_NN(name));
        return;
    }
    if (!CvROOT(cv) || !(methstart = S_find_methstart(CvROOT(cv))))
        return;
    if (!(aux = cUNOP_AUXx(methstart)->op_aux))
        return;
    for (i = 0; i < aux[0].uv; i++) {
        UV fieldix = aux[2 + 2 * i + 1].uv;

        if (fieldix <= (UV)maxfield)
            av_push(slots[fieldix], SvREFCNT_inc_simple_NN(name));
    }
}

/* Fills slots[] with the names of the methods and ADJUST blocks of each
 * class in the :isa chain that use each field slot. Methods are found
 * through the class's symbol table, so lexical and anonymous methods are
 * missing. Up to perl 5.44, :reader methods lack the method flag, so every
 * sub compiled in the class is checked; only methods have an OP_METHSTART.
 * A subclass's list of ADJUST blocks also holds those of its base classes,
 * so only blocks compiled in the class itself are counted. */
static void
S_slot_users(pTHX_ SV *object, AV **slots)
{
    SSize_t maxfield = ObjectMAXFIELD(object);
    SV *adjust_name = sv_2mortal(newSVpvs("ADJUST"));
    HV *stash;

    for (stash = SvSTASH(object); stash; stash = HvAUX(stash)->xhv_class_superclass) {
        AV *adjust_blocks = HvAUX(stash)->xhv_class_adjust_blocks;
        STRLEN bucket;
        SSize_t i;

        for (bucket = 0; bucket <= HvMAX(stash); bucket++) {
            HE *he;

            for (he = HvARRAY(stash)[bucket]; he; he = HeNEXT(he)) {
                SV *entry = HeVAL(he);
                CV *cv = NULL;

                if (SvROK(entry) && SvTYPE(SvRV(entry)) == SVt_PVCV)
                    cv = (CV *)SvRV(entry);
                else if (isGV_with_GP(entry))
                    cv = GvCV((GV *)entry);
                if (!cv || CvSTASH(cv) != stash)
                    continue;
                S_add_cv_to_slots(aTHX_ cv, sv_2mortal(newSVhek(HeKEY_hek(he))), slots, maxfield);
            }
        }
        for (i = 0; adjust_blocks && i <= AvFILL(adjust_blocks); i++) {
            CV *cv = (CV *)AvARRAY(adjust_blocks)[i];

            if (CvSTASH(cv) == stash)
                S_add_cv_to_slots(aTHX_ cv, adjust_name, slots, maxfield);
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

void
field_lines(SV *ref)
  ALIAS:
    field_files = 1
  PREINIT:
    SV *object;
    SSize_t maxfield, i;
    const COP **cops;
  PPCODE:
    object = S_class_object(aTHX_ ref);
    maxfield = ObjectMAXFIELD(object);
    if (maxfield < 0 || !ObjectFIELDS(object))
        XSRETURN_EMPTY;
    Newxz(cops, maxfield + 1, const COP *);
    SAVEFREEPV(cops);
    S_slot_cops(aTHX_ object, cops);
    EXTEND(SP, maxfield + 1);
    for (i = 0; i <= maxfield; i++) {
        const COP *cop = cops[i];

        if (!cop)
            PUSHs(&PL_sv_undef);
        else if (ix == 1)
            PUSHs(sv_2mortal(newSVpv(CopFILE(cop), 0)));
        else
            PUSHs(sv_2mortal(newSVuv(CopLINE(cop))));
    }

void
_field_users(SV *ref)
  PREINIT:
    SV *object;
    SSize_t maxfield, i;
    AV **slots;
  PPCODE:
    object = S_class_object(aTHX_ ref);
    maxfield = ObjectMAXFIELD(object);
    if (maxfield < 0 || !ObjectFIELDS(object))
        XSRETURN_EMPTY;
    Newx(slots, maxfield + 1, AV *);
    SAVEFREEPV(slots);
    EXTEND(SP, maxfield + 1);
    for (i = 0; i <= maxfield; i++) {
        slots[i] = newAV();
        PUSHs(sv_2mortal(newRV_noinc((SV *)slots[i])));
    }
    S_slot_users(aTHX_ object, slots);

bool
_is_class_object(SV *ref)
  CODE:
    RETVAL = cBOOL(S_class_object_or_null(aTHX_ ref));
  OUTPUT:
    RETVAL

void
_register_accessor(CV *accessor)
  CODE:
    if (CvISXSUB(accessor) && !S_is_accessor_xsub(CvXSUB(accessor))
        && accessor_xsub_count < MAX_ACCESSOR_XSUBS)
        accessor_xsubs[accessor_xsub_count++] = CvXSUB(accessor);
