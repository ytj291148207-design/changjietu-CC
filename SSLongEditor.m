#import "SSLongEditor.h"
#import "PCWConfig.h"

// 对齐截图工具编辑器：浅色页、顶部取消/套壳/保存、底部工具行（选中放大站起）、
// 每工具参数滑杆、标注把手拖动/缩放、放大镜 A/B 区、裁切、撤销/重做/复制。
typedef NS_ENUM(NSInteger, SSETool) {
    SSEToolPen, SSEToolArrow, SSEToolMosaic, SSEToolRect,
    SSEToolHighlight, SSEToolText, SSEToolMagnifier, SSEToolCrop
};

static UIImage *SSEIcon(NSString *name, CGFloat pt) {
    static NSDictionary *cache = nil; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        NSDictionary *enc = @{@"pen": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAAE7ElEQVR4nO2dS4tcRRiGn4ohGUUFjWi8IzpCUEFXggquBDUmarwhbt24cefC3+BKUXDlStFMVGRkMs7KCy4CXiLiBSWKlzAaMEFxMkbJ8Lqobuakp6fPOX3q2l3Pcqam+qv3q3qrTlX1GSgUCoVCoVAoFArThokdQCpIMsDNwG7gTuBSYCdwHnAMWAaOAAvAkjHmRKRQJwtJ50p6RtLPas5pSe9KuiN2/FkjaZ+koy2EH8Z+SRfHbktWSNoq6aWOwldZlnR77HZlgaQZSfMOxe+zKml37PYlTU/8RQ/iV5NQRsIwJG2TnTh987uknbHbmxSStks6GED8Pm/EbnMy9MR/OaD4fW6L3fboyNrOvKQ1dV9utmU+dvujUhG/z/uBE3Ba0o66OLeEECM0krYD7wB7Kj/eBfwbMIyzgLvqCk1cAiRtAw4A9wz86hLgUOBw7q0rMFEJ6In/Jmf2/Co3AivhIuL6ugITkwBJM2y0nUF2AJ+GiQiwu6kjmYjt6AY9v8oqcBy40mtQllPGmLNHFch+BLQUH+Ac4E9gzVtQ69TaXdYJGEP8PjcBH7uPaAO/1RXINgENPX8UtwLfuYtoKMt1BbJMQK/nz7FxqdmGGexx4x9OghrOh3UFskuAg55f5TLsee9JB3UN42BdgaxWQT3x36Zbzx/GYeyT8ozDOn8yxlxTVyibEeDIdjbjFux88LfDOl9oUiiLEeCx5w/yNXbL4qKO9fwC7DLGrNYVTH4EBBQf4AbgP7qvjp5uIn7yaOOWcij+kfSR7DlCWxpZT59kLUjW898C7osYxlfA+cBVDcvPA/uMMSGesv0he3sh5BnuKFZkD3NWasotytpl3ijc7YW2HJf0gaw9DbKkMcVPyoIUdsIdl2PAt8AscDnwHvCgMeZU1Ki6orRspwlrsrctOtlOEiNAaUy4bVkCHuja86MnYJrFh8gJmHbxIWICiviWKAko4q8TPAFF/DMJmoAi/kaCJaCIP5wgCSjib473BBTxR+M1AUX8erwlQOtXxO/29RkeWMRurAW7xu7lSFLrV8RzEn8Je5gS8jsE7hNQEd/FvZ1QBLWdKk4TIGkL8Bqw12W9nlkE7o+1n+96BDwHPOy4Tp9EsZ0qziZhSU8Ar7qqLwDBJ9xhOEmApCuAL4ELXNQXgGieP4grC3qFfMSP6vmDdE6A7BtCar+OmQjRPX+QThbUW/V8hn3VV+okYztVuo6APRTxO9E1AU85icIvyYoPHSxI0tXAj6R9wzqJpeYouoj3WMe/901yE+4wuiYgVZK2nSpjWZCka7EvMU2RbMSH8UfAo06jcEdSD1lNmKQEZOH5g7S2oETtJyvbqTLOCEht8s1WfBgvAY84j2J8shYfWlpQYvaTvfjQfgSkMvlmt9rZjBwTsEiGq53NaGxBkmaB7z3G0oQF4KFJER/ajYDYh+2vk/jGmlckfRHo24fDeL53+DOdSJqNJPwJSY/Hbr9PtjYsF8N+loAnjTFHI3x2Wiis/XwjKaWHvbgojP2sSVqQtFdT5vVNLMhnb/wE2A/MGWN+9fg5ydIkAa4v2h7G3p6eM8b84Lju7Kh9EJN0Evu63y70RT9gjEllLykJmoyAvxgvAUV0F6jdf5z7XNKzkq6LHffEIOlCSUeK6BHpJeFF2f9EtCLpUBG9UCgUCoVCoVAoFMbjf9JNZlUAbTQjAAAAAElFTkSuQmCC", @"arrow": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAAE40lEQVR4nO2czYvVZRTHP8fKhCkKlQSbhikIe7FFewlKXEWrKAr/gihoEQS2iBZBGwsqgrAgcJLSiN5LFzbIBBWEBKJjTurY6zjTtaLEUsdvi9+9cNF5uXPveZ7n3tv57GYYzvf8zpnzvJ3n94MgCIIgCIIgCIIgCIIgCIIgCPod8zIkaT3wCLAJWF3/9e/Ad8ABYB8wZmZ/eWkGdSQ9LOlfLc45SWOSnpB0Y2m/+wJJ61sM/lzsl/SkpMHSz9GzSHqlzeA3MyvpC0mPS1pV+pl6CklHHBLQzBlJOyXdJ+mK0s+Xmo4nYUl/ANc4+DIXvwE7gREz+zqRRlE8EvA3MODgy2IcBkaokvFjBr0seCTgKHCTgy+tcgH4EtgOvPW/X9ZK+tR5DljqfLGrPl9cXjoW7bDMwcYBBxvtsgJ4APgQOC7pOUm3FvRnyXgMQfcCHzv44skhqiHqDTObLu3MQngk4GqgBnTjknEWGKWavN8xszOF/bkEl7MgSWPABg9bCakBb9NlS1qPOQDgfSc7KVkFPAp8JWlc0hZ1wRGIVwUMA8e87GWkeUm7w8xO53bA8zh6P3Cnl70CnAJeBV42s6lcol5DEFTjay+zEngKmJS0TdKaHKKeFTAInMA3qSU5BTxoZntTirgFy8x+oup69QsrgQ8krUsp4v3f+qazvdIMAI+lFPBOwLtA1212OiRp69Q1AWb2J/CRp80u4EhK4ykmzH4ahmaB11MKpEjAbqpOVj/wopkdSingngAzO0fVRux1RoEtqUVSrdlHEtnNxThwv5mdTS2U7OxG0jhwSyr7CfkZ2GBmkznEUu5ae3EyPglsyhV8SFsBg8AkcFkqDWemgXvM7GBO0WQV0GNHEzMUCD6kPzjrhcl4BthYIviQuIEiaQCYAq5KqdMBjeAXu9mRtALqHab3Ump0QPHgQ56z+24chroi+JChhytpGdVq6IbUWi1SAzab2Z7SjkCGCjCzC8CO1DotUqPqdG2TlPM+67xkucVQvy6Y9FCrBRrBv7n+8w/A3WZ2rJxLmfq3ZjYOfJNDax4uDj7AEDBauhJyNtC3Z9RqZq7gNyiehGwXqVS9+/ULsDyXJgsHv5liw1G2CjCzGvBZLj1aDz4UrITcd3hyDUNLCX6DIknIepdT0nKq8/bVi/1tB7QT/GayDkdZK6DeYdqVUKLT4EPmSihxjTDVMOQR/AbZkpA9AfWXIw47m50BNuO7whoC9tav3iej1EVazypoNFP2AHdRvafgxTCwr/RmzR1J10s67/Ca6rSkOy6yPSTpqIPtZk6oD5Owu8OgXBL8JtuRhMWQ9FAHwZhW9YGohexHEhZC0gpJtTaCMCXp9hY1hiVNOiZAko5LGkodnyxIejZV8Js0UlTChKS1qeKSDUnXqfreQyv8Kum2NnVSVMK3qnb2vY2k11p42IPqcD2eKAlPO4WhHJLWaOG54HNJ1zppeSdhwsOv4kjaKOn0RQ93XtLzci5z5yT84+lbUSStk/SSpE8kvaA2x/sWtbySMJnKx77HKQlbSz9HT9NhEr6X1K1XLnsHtbdPOCmpF18+6U6WWAnTWuJmMGiBeiUs9hHaKc1zABg4IGmtqh3uXExI8ui2BQsh6UpJz6iaF86qOgHdqupdhyAIgiAIgiAIgiAIgiAIgiAIgiXzH9rLYTAH6CEFAAAAAElFTkSuQmCC", @"mosaic": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAAEUklEQVR4nO2dz29VRRTHP0OLSItsiLTAFtFEIiCBDdGlNMACXOiGJXv+CRcibHQLf4G6UyllB0FXhZDwI/zagq0uq68q8MbFjDGU93rOzJ3bC2/OJ2n60szMPe98e+78uHPngGEYhmEYhmEYteHavoD3fhx4F9gJ7ACmgO3ANLAF2BPtGAfWxc/PgT8GNDcJvCFc8h/gzyF1xwEP9IFn8fNt4DdgAXgCLAKPgUfAfefcM903zaO4AN77SeAIMENw7m5gQ+nrrBF/AXeAm8AlYNY5N0jcbIoI4L13wFHgFPAJsLFEu68gy8AccAG46JzzTRtsLID3/iPgG2Bv07ZeM24Ap51z15o0si63ovd+3Ht/FrhCfc4H+BC46r0/E/u5LLIiwHs/AXxLuO0Y8CPwuXOul1oxWQDv/RjwPXA8te6I8xNwPHXUlHML+hJz/iCOAl+kVkqKgNjhXkmtVxF94GPn3M/aCmpHxqHmdWBfhmE1cR04oB2iptyCjmHO17CfMAlVkSLAqXRbqkXtK9UtyHu/ibBeMqoz3NL0gK2aZQttBBzBnJ/CBHBYU1ArgKox4wVU/YBWAOt801Etz4h9QFznWALebGpRZSwDm6WZsSYC3sOcn8NGYJdUSCPAzua2VMs7UgGNANsLGFIr01IBjQDbChhSK6LvTIB2KRIBWwsYUitTUgGLgHYR+0/NPGAJ2FTEnPpYcs5tXq2AJgKyHzgbsu80AowVMKRWRN9pBMjeumKUEcCe/+Yj+k4jQKubU0ecp1IBjQBFN6NWxqAd3i9gfUC7iL4zAdrFBOiYIgLYKCgfi4COMQE6xgToGBOgY0yAjikigNEiGgH6rVsxuoi+MwHaxQToGBOgY0yAjikiQOPzECrGIqBjTICOMQE6pogAkwUMqRVxR6HtjGuX9VIBGwW1i+g76wPa5blUQCOA2IgxlCIC2M64fETfaQS4V8CQWrkrFdAI8KSAIbUi+k4jwGIBQ2pF9J1GgF8LGFIrC1IBjQBiI8ZQxH9ei4B2KRIBDwoYUiui7zSvqY4RjquxE7PSWAbecs6tOhkTIyA2II5njZe4JTkf9BuzbjY0pkZUPtMKcKmBIbUyqymkPbZyAvidcBqgIdMD3tacpq6KgNjQ5aZWVcSs9ij7lM25FzKNqZHz2oKph3fPEzJHGMOZBw4WP7w7Nngae0K2Gn1CXhn1Y9yk9wNiwppzqVZVxBnn3C8pFXJTmHwHnEitO+KsTQqTOLs7SUhcYwR+AD7LybqX9YpSHGKdAL6i7j6hT8ip82lOBiUok8jtEPA1IXNETcwTOtyke/5KSqYynCFkjphhdGfMPcKyzHlg7pVIZbiSuGwxE3/2Ae/z+i5lLxOyrd4g5JCcy73VDGMt0tmO8X862//S2E4TDjWdAj6IdqxHTme7ATm6esDfA/6+Mp3t0/j7LiF97SLhCdYC4SngQ+CBZknZMAzDMAzDMAwjhX8BAUv0GBh+Je0AAAAASUVORK5CYII=", @"rect": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAAC6klEQVR4nO2cy04UURRF1xVjNAYTRBOdGAj8AMwZ+xjpT/EjxkfiB+hHqMyVgTrRgQ0+YjTSeBx0O4CE1LE51adPs1fSs0Oxbu8uqlPc2iCEEEIIIYQ4a7RJfsjMrgN3gQ1gDVgav64CF4FF4HzHYYbAd+AXsAfsj1+7wA7wvLX2eRK/6r4nYmarZvbEzIbWP0Mze2xmK2fFt2sxW2Y2mMJCjjMws6159XX9CTKzVeAlo1M2gz1gs7X23jNcyfec84Db5C2G8e/e/o/5Mr6dZ4CZXQM+0n2R6ptD4EbXha6ar+cMuEf+YgAWgNuOuVK+ngA2Tu8SxqZjppSvJ4C1AJEo1h0zpXw9AWRezI6z5Jgp5VstAI9LKV9PAJ5P3bTwuJTy9QSwGCASxRXHTClfTwCz8JXuHwuOmVK+ngAmumPaE3Pn61mQ93bFNJg737lbkHNmWiiAZEICED3iCeBP7xZ+PC6lfBVAvyiAZEICsACRKDxvbilfTwDDAJEoDh0zpXw9AXwLEIniq2OmlK8ngL0AkSg8LqV8PQHsB4hE4XEp5VstgC+OmVK+ngB2A0SieOOYKeXrCWAnQCQKj0spX8/GrGXgE/n/6BgCNx0bs0r5dp4BrbUB8CzK6hQ89Wz/LufrOZKNtly/Im/HwYDRZtcPnuFKvq7b0a21d8B9cr5jD4AH3jcf6vm6MbMVM3tkZgdT2Gd/YGYPzezWPPtO+ojSMnCH0d7HdY4+8nMJuABc7jjMD+A38JOjj/y8BV4DL1prIZ/gar5CCCGEEEKI+UZdETPoeyJWrHuhmm/XYkp0L1TzVVdEP6grgiK+6oroD3VFJKOuiBlAXRHJqCsiGXVFJKOuiGTUFZGMuiKSUVdEMnpSPhkFkIwCSEZdEbOOnpTvF1UVJKMAklFXRDLqikhGXRHJqCsiGXVFJKOuiGTUFZGMuiKSUVdEIuqKSEZdERTwVVdEPOqKqOSrrogZ9BVCCCGEEELMN38BNDXlm299a5MAAAAASUVORK5CYII=", @"highlight": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAAD/UlEQVR4nO3dS4gcRRzH8V9FMUZEfCCIDyS7EoywYggqYg5BEA9qclHiyYMi6EXvKjgeEryKePAFigc9iAhiwEQNqyGnEKKHCGGNGIiviw+iGLPZr4fegThmxu3tx696+v+5d8+/flVT1TPdUyOFEEIIIYQQQgghhL5I7gLaBqyTtEXSpZIWJB1OKeGtqgeABDwM/My/HQLucNc31YDLgX2MdwZ4DujdjNA4YD3w9YTwz/YWcIG75qkB3AT8sMLwh3YDF7pr7zzgRuD7kuEPfUyxWIfVAOaAn1YZ/tBe4CJ3WzoH2Ej5aWecz4GL3W3qjJrDH5qPTlgBimln9Bq/LnuJNWE8mhn5o/YQV0f/RbMjf9RuYK27zdmgnZE/6l3iE7Mt/KGd7vZb0e60M849dbSlc28lYKOkzyRdZS5lQdJcSumvKidZU1MxrQDmJM3LH74k3SBpW9WTdKYDlsP/VNKV7lrOsqnqCTrRAZmGL0mVph+pAx2QcfhSsRZVknUHAPdKOqg8w9+TUvqi6kmyvQoCtkt6X3kOkpOSNqWUFqqeKMfG5R7+oqSH6gg/S8D9FDfJc/W4O6PGABuA390JT/C0O6PGANcBJ9wJT/CMO6PGAOuAg+6EJxi4M2oU8Lo74QkG7nwaBdwJLLlTHuMFdz6NAtYAh90pjzFw59M44AF3ymNM98gfIs+Ftzfh3+dO+hwG7lxaA+x3pz2iHyNfkoCt7rRH9Cd8SaJ4+jgXvQv/FvK57u9X+JIEfOBOfdnAnUXrgG3u1Jf1b+RLEqv/xUqddrlzsAB2upMH9rtzsKC4y+VeeLMMv/Gb8sBtkg5IOq/p15pgPqW01fj6YzV60xuYlfSevOHvyzX8RgHXA9865xzgWXcOFsAscNwY/CngUXcOFhmEfwLY4s7BAu+0cxp4EbjEnYMFvpF/GngT2ODOwAaYMYR/CngNmHG33wq4BjjWYvAnKaaaa91tt6PYCOlIS8H/AgyAK9ztzgawq4Xgl4CPgBx+F1a78ysef0TSGTX3Sfe4pLtTSkcbOn/3ATdTPFr4R80j/xPiF+krB1wGPEn1J92WgJfc7ek0YDPwMsXCWTb8p9z1Tw1gLfAg8CGw+D/hLwKPuWueWhTbRz4PLJwj/D+BHe4aHSyLHHC7pO2SZiV9J+mVlNI3jlpCCCGEEEIIoW3ZfttI8U3oDkl3qfi/l1z9LelLSa+mlH4re3DOHfCGpEfcdZRwTNLmlNKvZQ7KcT+e4daUXQpfkmYkld7KJssOkLTeXcAqla471w44pBp2JDQ4UPaALDsgpfSjpCfUrU54R9LbZQ/KdhGWJOBqSbdKyvmvpZB0NKX0lbuQEEIIIYQQQggr8A9/8MRhJAZynwAAAABJRU5ErkJggg==", @"text": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAADbElEQVR4nO2dPWsVQRSGnyMhoOAnfoCNWElMLX6V/gq1EFsrC4OCvyDYWFgLgooWiqil2IhaaCuKhcbKIoZE1BQaPRb3IkLiHXd2Z8/de9+nCWSYc3bOszO7c/eyF4QQQgghhBDjhjUZzN0ngSPAUWA/sAfYCWwBJvp/G81ZAAeWgBVgEZgHPgCvgKfAMzP70VSyRorh7ruAGeA0sK2JmEPMAnAVuGRm83WD1Rbg7ieBK/TO7nFiEThjZrfqBFlXp7O7nweuM37FB9gK3HT3mTpBsmeAu58AbtRJPiI4cNzMbud0zhLQX/PfMJ5n/losAvtyrgm5S9AMKv7fbAXO5XSsPAP6t5ofGf27narMA7vNbKVKp4mMREdJF38OuAa8BN7Ru3X7DiyZmWfk/IO7D+xvZrXu7Nzd6M3uSWA7sBc4AJyit6/5FzuAw8CTOvn/5wAv+mDeu/vmgvkHUjDvFnf/kEh/oWrcnGvA/kT7NTP7nBF3qDGzJXqzehDTVePmCBg0DaG37IwqLxLtqdqsIkfAzkT7XEbMrjCXaE/VZhU5AlLre+3PR4aYhUR75WtfjoANifZvGTG7QmpsqdqsIkfAZKL9e0bMrpAaW6o2q8gRkNo7/MyI2RVSm6zK+6ocAamNzq+MmF0hNbbK9SwhYJRJbfQq16bW84A1j6DmRw1DzvALGGVKnFwSEIwEBCMBweQIWBzQ9in3QDpEo+PPEXB3QNudjHhdI3b87r7d3V+v8TDilbsXf0wZ9UDmr/yNjj/3WxGbgLPAsf6/HgGXzexLTryKuYs+kvzPY2hs/J3b1Q6DgCbRXVAwEhCMBAQjAcFIQDASEIwEBCMBwUhAMBIQjAQEIwHBSEAwEhCMBAQjAcFIQDASEIwEBCMBwUhAMBIQjAQEIwHBSEAwEhCMBAQjAcFIQDASEIwEBCMBwUhAMBIQjAQEIwHBSEAwEhCMBAQjAcFIQDASEIwEBNOKAHefdveH7r6cettJ3beh1I3fP8YH7j7VRm3aeLPINPAM2FQ6V8N8Bg6Z2ZuSSdqYAbN0r/jQexH3bOkkbcyAZWB96TyF+GpmG0smaGMGjPKLXGvThoDHLeQoxaPSCdpYgqaA52T8uEEwS8BBM3tbMknxGWBmr4FDwH268eMOX4F7tFB8IYQQQgghxHjyG4iQ7OJzTDJLAAAAAElFTkSuQmCC", @"magnifier": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAAFtklEQVR4nO2dXYhVVRiGn8+fwmqaVKQyJbX/LqLMsCRMAyW8ki6SCgsqKLG6t7qry/KnsMKpC8tuvAuFQuqijPB/osLo3yhFxwHTQZvM8e1i7TDGGc8+a6199jl7rwfmZjjr/b7zvbPWnr3P+taBRCKRSCQSiUQiUTes7ASGI2kCMDv7uRW4HrgGmAJ0A+Ozl54BjgH9wEHgZ+BboBfYZ2Z/tTZzP9rCAEm3AEuBB4C7gYsCJU8DO4CPgA/N7LtAveohqVvS85J6VTy9kp6TdEXZ77t0JE2TtE7SQAsKP5wBSWslTSu7Di1H0kRJqyUNllD44QxKWiNpUtl1KRxJJukJSX2llnxkjsrl1hbXwujILTfbyq1xLrapasuSpCWS+ksubDP0S1pSdt2iIOkFSUMlF9SHIUmryq6fN5LGSuopuYgx2CBpbCtqFu3iI2kcsAlYFkuzZDYDj5rZmSKDjIkhImkMsJHqFB/gIeC97L0VRizx1cAjkbTaiYdx760wgpcgSc8Ab0XIpZ1ZYWZvFyEcZICkucDnhD88a3dOA/PNbGdsYW8DJHUBXwGz4qXT1vwK3G5mJ2KKhlwDXqU+xQeYCbwWW9RrBki6F7f0VPMZyugIWGhmn8USbLqA2Q3KbuCOWEl0GF8Ds81sKIaYzxK0nPoWH+A24PFYYk3NgOxu93vqtfaPxAHgRjP7J1So2RmwjFR8gBlEuutvdgbsAu6KEbgC7DWzOaEiuQ2QdCewJzRgxZhjZntDBJpZgpaHBKooj4UK5JoBcp+Z/o7bIJU4xyFgupmd9RXIOwNmk4o/ElNxtfEmrwGLQoJUnMUhg/MaMD8kSMUJqk3ea0A/MDkkUIU5Bkw2M/kMbjgD5PbLpOKPzkRguu/gPEvQTb7iNeJm34F5DJjpK14jZvgOzGPA1b7iNWKq78A8BlR/B3E43jXKY8ClvuI14jLfgXkMaMkWvQ5nnO/APAZ4P+eoEYU+C+qIbsOSOeU7MI8Bf/qK14hjvgPzGHDEV7xGHPYdmMeAA77iNeI334F5DPjRV7xG/OA7sOHT0Gwj1gngEt8gFWcQ6PJt5Gg4A7IdYPt8xGtCb0gXTd4PZL7wDVADtocMzmvApyFBKs4nIYPzfiJ2MdAHXB4SrIIMAFPM7G9fgVwzIAuw1TdIhdkSUnxobmPWppBAFeWDUIFmtiaOxZ1KdW1o0IrwBzAjtE8g9wzIAr0ZEqxirI/RpNHs7uhu3G13d2jgDuc47q8/+EFlU/0BZnYcWBsatAKsi1F88OsR68I9+7gqRgIdSB9wQ6x21aZ7xMxsAOjcI13CWRWzV9i3TdVwd8cLYyXSIWwH7vPdhjgSIZ3ys3Cd8l2xkmlzTuI65X+KKerdKW9mvwArI+bS7qyMXXwIPK7GzN4HCjlFpM3oMbONRQjHOK5mPPAxcH94Om3JflxnfNAzn9EIPrApa1Z+EHc9qBqHcQeIr1FBZ4tGOTEru0FbDHwTQ69NOMK5e50VwPoiTIh2HpqZHcUtQ7tjaZbIIeDKYb8rxISoB9KZWT/OhC0xdVvMXkbfbl7YTIiKpDGSXlZnHd46JOkVSeMkvdHgtRtU8GmKUZC0WNLBggsXg0OSFv0vb1OFTJgo6V1JZ4utoRdn5XI7r8FCVTIBQNI8STuLrWdT7JA0r0HOeUzoUQeZYJKWStpTbG0vyO4sh9znZKhKJvyHpAWSNqs136gxmMVa4JlrNU0AkDRJ0lOStko6FbHoJzPNJxXhq0qKMqGt/p+V2wA2F7iHc98jdh0wocHQQdyOjf24/+O/BHbFfn4jt2y9Djx7gZe9Azyd9wibtjJgNCRNwX2R2wTc0QDgOndOAf1m1tfCXKKbkGiSopajRBNkJqxvYMJLZedZaXKY0LKlsbY0MGGg7PxqwQVM6Ck7t9qQmfCipCOSTmQX4XTORiKRSCQSiUQikTiPfwHqRPevPsEGEgAAAABJRU5ErkJggg==", @"crop": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAAFcklEQVR4nO2cTY8VRRSGnyMfIiiIOhM+QowLVi4UQ4IbN8NGFiqaqAvjQv0TrmQhmCFxxx8wakxwpWMiuiAuVXAimujGlTEzGBAQQfkY4GXRPSAzXXe6uKe7uu/Uk9zkprpT53S/1V1dp04VZDKZTCaT6S+SVks6KGlW0oykSUmrU/u1bChv+EImU/u1bChb/kJOpvarD5hHJZJUWbmZS/2jzD2pHVjuZAESkwVITBYgMVmAxGQBEpMFSEwWIDErqwrLOM67wOvAZm+jzvVfBf6tKJ8DLpa/y8BZ4BQwC5wEfgN+NrOZIe37E4jtRNN0/U6clvSFpLckPdLmfYZAKELSLA4tPxSKkDQDbBm2/ga4DnwJ7DOzH9swGOoDgq13xFkBPAdMSzosaVvTBkMCfNSw3abrHxYDXgFOSNrTunUVEyyTKiZX7pqm62+JOUmvNXWvex+OlrQKuL/i0L3AWmB9+X8c2ETR9zwKPAE8Xh5bimvA82Z2xMNnd0JNJ7VfSyFppaQJSYcknVniSTijFvqEu6KvAvwfSRsk7S9fOSEOp/azklEQYJ7yiTgbuKQbkp5M7eMiRkkAAEm7BzwJn6f2bxGjJgCApAOBy5qT9HBq/+5gRAXYoHDH/IaXnRwNDWBm54FPAof3tunLkoziEwC3OuQqTnnZ6P1ArElUDPIuUD1Y22JmQyef5VfQAMxsDvg1cNjlc7RyQiYlklYAe4AJYBcwBmwsfytqVnMdOFf+TgHHgKPAETO7EenST8COivLtQDdCE159gKStkqZD9TlwXNLWSJ/2Bep6L/b6qujMK0hFy58CnmrQzE7gM0kx1/1noNxlqrYzAlC8dpq8+fPsBJ6NOD/U0W5y8KVTAkx01NZfgfL1Ho50SYBdLdp6OuLc/wLl6zwc6ZIA4y3aGos4tyrlBUZQgI0dtXUxUF41CxdNlwRwuaCaPBBx7pVA+SoPR7okQN1Blgcx1x0az7jcOy8BKp2UFBMLarMxxNgKjZy7LwBxwb42BYh52nohQKNONkBMw8gCJCYLkJheC9DrCZmSXgjQ6KdaA8SEynshgIeTsRMlw3A94twsQAPUtmVmHp/YQbwECLWomPpjWuWwtCn2QLwEmAuU10n9nueChyM1+adFWwPxEiAUM18bUcc5D0c6aGsgXgJ4xMxPezhSk9AsV+t4CeARM//ew5GafNuirYF4CXA+UB6z7vaohyM1+aZFWwPxEiCUuhGTOXAE+MHBl6U4BnzVgp1aeAkQSt2onTtTZqztpVkRjgMv3UV2XGN4pSaGBHgsphIzm5G0iyJvZzeLUxPr+nuN26mJp4HvKF5xX3fp5rshaU8gfW86tW8ehPIcU/t1CxU5nVVcUpHi3WuaFMClDyi3fKlatLAGeMbDRmJmK8pctrnxDBcfC5S/6GgjFVV7W3RrvwsV++1UcUbShtT+DYPu3Nuim5uTSxqTdC0gwv7U/i0LJE0FBJiT1Gb28/JE0g4Vy/mrOCtpd2ofRx5Jn4Y+28on4UDf+4ROI2mb6m39ckjFOtzOLRRsk0bSRlRs8zVFvdDBFeAXitWIv1ME9k5SxOwvA38Dl8r/C7lsZpc8fE5FY3k7Krb5+oAOLoVtmVmKMcM7ZnZ14cFGE6fKJ+Fj4KEm7fSEg2b29sLCNvZ02wa8D7zchr0OM2tmi9YoN565ZmZ/mNmrFEtQpyhCxZmS1lIHzeyEmb1AMUv2JoUYbruO9IAPqwqTvxIkbabY+GI7t7eVHAceBO6jWI+7DqiKvawpz+ky6TrhUUFqbjuermYvLxuyAInJAiQmC5CYLEBisgCJyQIkJguQmCxAPXqRFzTKdD8vaJRRH/KCMplMJpPJxHET0LyWylRFTIAAAAAASUVORK5CYII=", @"undo": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAADeUlEQVR4nO3cvWsUQRgG8GdUEkVJsFCiZUBE/EBR7GIrWoqCIPkDNFhYaiGoYNInlZVi5VcEhaidNqk0Em200aTQ6IGoMREN6GOxK35l9m7ndu91554fLAdzd7Pvvu/t7N7e7AEiIiIiIiIiIiISD5KdJIdIzqTLEMkO67jaQpr8Mf5r0Dq26JHsIHlrkeST5Bvr+KJWJ/kk+co6xmhlDDu/O28dZ5QaTP4YyU7rWKPTwLBDkndJLreONTpKviEl35CSb0jJN6TkF8OFvInJKeRNAPsyXvYQwFYAVTjdnAMwny4fALwDMA3gCYBxABPOOZax4mWB7zuDeJIPAKvSxWea5AUAI8652SJXHLoHzADo8Tz9CMBmADEOPTUAA86560V1uKSojv4SVNgKWAvgGskRkkuL6DC0ABczntsJ4CmAr4F9V8EAgCtFFEEH4eaMOOeOm6w5ptNQkt0ke0j2ktxN8jDJsyQn6mwfSR6wDDyaIviQ7CP5LGP73pLssgywHYrQTfJ+xvadtA6wXYrg2xNekrQ982uTIvRlbNsO6/japQi+A/NASH+FfhFzzi0AOATgTsbL9gIYZXV/khzztG9raRRZ2NjvwpWcF0TyiGd77lnH9ocGhqNKzgsiucuzPY9D+ivrWtDP4egggNuel3wra90l++hpXxnSWWkFAOoeEy6Vue4SzXnasy5n20qPCYMkX6fLICs6OZdkl2cI+hTSX6yXjUvD5OztyyJPLTjncp/ZlToEReq7pz3ow6wC5Of7bVgFaBHfHhCUSxUgP+0BMVEB8vN90oPmDakA+fly5js2BHUmftoDjPlypgK0iO/b7kJIZypAfr6LbkHXglSA/HyXnX1XSTOpAPl1e9rnQzpTAfLb6GmvhXSmAuS3ydM+FdKZCpDffk/7ZEujaEck92RMMrCfmBUzJlMTn3uS/4LWUxNjlib/Qcan33ZybszSYcf3ySebnJ4eepdkVEiuRnJT4QoAawD0AtiC5IC7vc7bjzZz56RJAZhMSTkHoB/AOosYCjLsnBu1DiI3Jn/aV3VXaXWTXrOY/F3Zeot1F2QYwAnnXNPTK3UMyKcG4Jhz7kZRHVp9E75stN5QUwBOAdhQZPIBuz3gdPrYj/9jKJoF8Dld3uPXn3VMAhh3zgVNPRcREREREREREREREREREREREREDPwCUxP70WA6IJAAAAABJRU5ErkJggg==", @"redo": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAADfUlEQVR4nO3cvWsUQRgG8GeMJmI0RmyCFoLYKKj4QQRBe8FvLfIvCOofYMDC5lJaiFgqdhIQAzFqo72IQZGkkqTwJNgIBvIB8bHYlQS52fPem9uZu3t+sM3c3uzLvLtzuzOzB4iIiIiIiIiIiIiUhWQvyTGS3/NtjGRf7Li6Rt7g/3qpJJQkP+treUVya+z4Ol5BApSEMpCsFCRA3VGrkezLG1lJiIXZndBEnSSoO2olJSEBSkIClIQEKAkJKCMJLmTAG5F0AI4DOA3gCIB9AHYDGATQn2/bW3X8gFYAfAZwsmCfKQBXnHMr5YRUgOQAyVGS83XOnHayTPJ9nX0qlvYKegWQvADgEYA9IetNxCqAaQDDns8XnHNDjVa6qamQciR7SD4EMIHObHwAYL75rFkq3WyLZR3JHgDPAFxttq6E/f0dOFWwzxNLxU13QfmZf6PZehKW7o8wyev/8QP2geQ9kiMkh0nuJzlEcmepwRow5WcBkjtJLhQENkPyTOmBBZJ04+cBjhYE9pbkQJTAAmiHxnf03+fPqPFbH+SJguDU7ZQQ6G1PcNNRA2tCrMa3Pgcc9pS/sAYSE7OpxucAzhXsltR4zxvPGTISOzYL1l4XtFFa88EkP3oCLXpYSRYjLkuxjgXt8JT/tAaSqNcALjvnllt1AGsCfOP4i9ZAIntco2wKwKVWNr4ZyUXP5eq7MpLG7A6oQrKab5Wy+nzTYBzJVQBbanzU55xbbS6k7mLtgnzfM42JdzNrAnxXTtGEhdSgBEQWOgHSoCBzwmJnTYC6mkBCJ0BdU4OUgMisCfjtKe+xBtKtrAnwPe2mM2TbJqwJ8A269VsD6VahE9AOq52TYk3AL0/5oDWQbmVNwA9P+QFrIN3KmoB5T/khayDdypqAT57yi9ZApAHs0IVZbYPZ0sQ5TwJm2QYrn9seyTsFV8E7JaHFmL2MV7Q8fZbk2dhxpq6pwTOS1wCM19ltGsAkgC8AviK7hV0CsOSc67R1ROUj+aDgKmgH35gtTeyN3ZYmzN6QHI/bhkGMxWi/IOP3zN6UvA/gZoj6Iqk65/aWfdAgc8LOuTXn3C0A5wFUQ9QZQZRp1qCT8s65SQAHAYwCmAtZdwmexjhoS6cQSR5D9mcdR7H+Zx27AGzLtxTeJasia/y7WlYpIiIiIiIiIiIiIiIiIiIiIiLSAf4AnqO1R1aNDbIAAAAASUVORK5CYII=", @"copy": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAAE3UlEQVR4nO2dzWteRRSHn2M0Bm0l0Zb0QytiEVtto9LYTcEPdBVRsdilC8V1cePWlQsX/gOCW6E0DUJ1404xXVixtIkSxC/8alNrTbVR2tQeF3OFVBLfzJm5c+e9dx4ICck950zm987cuefOPRcKhUKhUCgUCoVC15C6A6jqMLAbuA/YAmwFRoENwI3AemAdcMMK5qv9fjlLwMUVfn8ZWAT+AC4B54B54EfgNPA5cFJELvj9R3GJLoCqDgD7gOeACeDu2DEi8xXwPjAFTIvI3w23x4aqiqo+r6pz2r/MqeoLqnpdqn6LMgJUdRSYxH3y28BHwAERma87ULAAqroLN4TvCG9OVvwATIjITJ1BggSoPvnHaV/n/8v3wLiInK0rgHmuq+bJSdrb+QDbgEN1nhNCHB+gPXP+//EobkVXC6YpSN1S8wvgnrjNyZZZYExErsZ2bB0B++hO5wPcDzxSh2OrAPujtqI/mKjDqVWAWhqTOU/V4dT7HKAut3PeYtsCbhOR8zEdWkbAGN3sfIB7Yzu83mCzM3Yj/sMCcBa4gMtiXgW0+psSX3wBBqufLy2LM4jrn0FgU/W1EzgWM7hFgK0xG4BLF58CBnAXPluA4cgxYnAReFlVNwOHRWQuhlPLOeBt4MUIsa8A07h7BSMR/KVEcenrV0XkmxBHlnPA5pCAFQvADG5t3W+dD+6Dux/4VFWfCHFkEeDWkIC4T/53wIOBfnJgBDiqquNWBxYBbrIGq/gYeCDQR04MAe+oaq9bpytiEeBmS6CKBeChAPtc2Y7xvJhagBnglgD7nHnJYmQRYLD3IasyFGCbO3tU1XuJbhEg5B5C7jskQhBgr69RSgHOEL6Cyp0xX4OUAtS+wyAD7vI1SCnAn0a7fmKTr4GlM63JsCWjXT8x6muQcgREv5+aIet8DVKvgtqOd5Yg5RTUhZs4SQQYMNh0Be/+LNNJXLIWoAtTUNYCdIEiQMN4j/IyBcWljICG8V4hFgEapgjQMEWAhrEI0IWkWjKKAA1TBGiYIkDDWATQ3ocU1koZAQ1TBGiYIkDDFAEaxiLA5eit6DAWARajt6LDFAEaxiJAF7YYJsMiQNQnxbuORYDT0VvRYYoADWMR4KforWgP3tdIFgFmDTZdIYkApygZ0dWoX4Cq1nJQfYQWk2QEALxntGs73jODVYApo13bSTYCpgHfejld2JqYRoCqxPtrnmZdSGN7Z4pDNmYdxlUZXyv9WZffD+9EpVkAEVFcSd9v12hiKY/Wb6QTAEBEfgWewVUZ70UXni3zTlQG7w2t6uuPAx/2OLQLI+CMr0GUzblVff3HgKeBE6sctjFGrMz52dcg2u5oEVEROQrsAR4H3gS+XHbI7bT/frJ3nizFa6xGgB2411gdrL63lb0i8omPQe3zsoj8hqs2e0xVt9NeAc4Bn/kapX5AYzJxvJRMicgVX6Pk6QFV/QB4MnXcmlkCdojI176GTTyi9Aorv3qwn3nD0vnQUIJMVZ8FDhFWgTEXjuBe+mbKdTXykJ6IvItbqq7lCjpXloDXCej8xlHVIVU9qKonUr4wMpBfVPUtdSu6YLLJ0avqncDDuLrS23BV2jfiyoCt59ol8zBx277ItReJvwN/4XI787idILPASeB4375xtVAoFAqFQqFQKGTBP3elaSQTkjO2AAAAAElFTkSuQmCC", @"close": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAAFTElEQVR4nO2dyY9VRRSHv9MmMiji2DJEQNQGFQXihihKkBYWipA47IwLEom4wBj/CUWN6Iqt7jRCFBwisYkhulVUQIaG2IxGBFpwXPTPRT0jTaBv1b11u/q9W1/y0puq807/TureqlenTkEmk8lkMplMJpNpGpbagZGQ1A0sBOZc8OkGrgKua/0F+B040/r7M7Af+BHYB3xjZr+Mruf+jKkASJoIPAI8DCwF5lHdRwHfAzuAPmC7mf1Z0WbnIKlL0mJJmyQNqn4GJb0jaaWkK1L//8mQNF7SOkmHRkH0y9Ev6XlJ41LrMWpImijpZUnHEwp/McclvST3COxc5Ib94aRSj8wRSU+m1ik6kmZJ2ppY3BA+lDQjtW5RkLRa0unEgpZhUNLTqfUrjaRxkjYmFjEGm1TjS7qWdYCkG4BtwKI67CfgK+BxMzsd23D0AEiaBnwG3BPbdmL2AivM7EhMo1EDIGku8DlwS0y7Y4gBYLmZ7YtlMFoAJE3HDdWZsWyOUY4BD5jZTzGMdcUw0nrmb6fzxQeYDnwi6foYxioHoDVD2AbcWd2dtuEuYGuM2VGMEfA6nTPbCeF+4NWqRiq9A+SW7e9XdaLNecLMNpftXDoAkmYB3wKTy9roEM4CC8q+lKs8gt4iiw9wLbCxbOdSAZC0GlhZ9ks7kFWSSukR/AiS+818D82YcoZwGLg7dLuzzAh4gSz+pbgVWBvaKWgEtOa9h4BpoV/UEE4As83sL98OoSNgDVn8kZgKPBvSwXsESOoCDuKGWuby9AN3mJl8GoeMgCVk8X24DXjQt3FIAJ4J96WxeGvl9QiSNAH3gskLLz9+A6b4TEl9R8BysvghXINLryzENwBexjLDWOrTyDcAXsYyw1jm06jwHSCXIn7Sp21mGEPAzWZ2aqRGPiNgIVn8MnQBC3waFTGnui+NpVC7HIB6iRKAngiONJUoAZgSwZGmUqidTwAmRXCkqRRqlwNQL1ECcHUER5pKlABkasQnAOdr96JzOVfUwCcAhUYylyUHIDFRAnAygiNNpVA7nwDsj+BIUyk8SeMTgGjHcRpIDkBiCrXz2ZC5CVeDJ+8JhDEEdJvZryM1KhwBrWJHP8TyqkHsKhIf/FfCfRWdaSJemuUA1IeXZjkxqx4GganRErNahj6o6lWDeM/3oEbIr6HvlnSmiXhrFZqefgCYXcajBnEQ6Imenm5mQ8BrZb1qEBt8xYd8RCk2R4Hbzexv3w5BO2Itw2+EetUgNoSID+WPqe4GZoX27XD6gXkhB/SgxJ6wmf0BrAvt1wDWh4oPJTflzexT4KMyfTuULWb2cZmOVYp1zAB24WolNJkzwPyyteRKp6WY2QDuMJr3lKsDEbCmSiG/SnlBZrYNeLuKjTbnTTPbUsVA5U2W1tqgD1dBqknsBHrN7J8qRqLsckmaDHwJzI9hrw3YDTwUo5BrLlsZzlFc2cqBGMai5Yaa2TFgBa64aacyACyLJT5ETs5tVZRdBHwX0+4YYQ+w2Myi5klFz442sxO4c8Vfx7adkJ048aPWjYaa0tNbL6clwCu09zpBuOKEvWZ2JrUzpZC0Su17gcNTqfWLgqSZcteCtAubJXVeBXhJjynttVVF9Et6NLVOtSJpgqQXJR1Nq/UwjkhaL2l8an1GDbk7ZtZKOphQ+AOSnpN0ZWo9kiLpPrkLf06Nguhn5a4y7JWUPOE4uQMXIvcIWNb6LAXupfpUeQi3b7ED+ALoK7NzVRdjKgAXI+lGXLmcHmAu/19nOwm3EfTfGebzuCrm57j0dbaFWcqZTCaTyWQymUwmM1r8CxSCPygvpIsmAAAAAElFTkSuQmCC", @"done": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAABW0lEQVR4nO3bQU7DMBBAUa9aNr027XkQqhAX6CVgieAS6LPxogqhdVPbI5z/pOwn39UskjQlSZIkSZIkSZIkSZIkSZJ6A7bAAfjM1wHYRM+1Cjn+kd/20bMND9gATzPxAb6i5xvalfgAH9EzDuvC2jn3GD3nkArjH4Ft9KzDKVg7AC/AQ/SswzF+IOMHMn4g4wcyfiDjBzJ+IOMHMn4g4wcyfiDjBzJ+IOMHMn4g4wdadfx889PvZrq9slt1/JRSysGnurw3XX38lFLKv/ruN2787MIBNAtg/DPA/kqIquvI+BN0/JbG+H/oEcb4V7QMZPxCLUIZ/0Y1gxl/oRrhjH+newIav5IlIY1f2S1Bjd9IYdhX4Nn4jRQegvFbouyxxRz/FlTLgkMwfm2UryPXTisFh2D81vI6ep+J/+ba6QTYASfgO18nYBc9lyRJkiRJkiRJkiRJkiTpH/oBhVF+MFu9XAkAAAAASUVORK5CYII=", @"shell": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAAE8klEQVR4nO3cS2hcVRzH8e9fME1aralWpYivttqKosHia6EbddlGRSlCoRJiW0EtKrgUcVV1pQtrfeAiVRSkUtypG01Bja9UsILFYBE0iWltUtpMUpifizOhtWRm7mvm3pn5fyCr3HPuuf9zzp1zz73ngHPOOeecc84555xzzjnn2p3lXYAoJPUAtwP3AHcCq4HLgYsqh0wDE8AY8A3wJTBiZqXml7ZNSFohaVDSF5JKiq9USTsoaUXe19MSJC2RtFnSfklzCYJezVwlz82SluR9nYUjaZ2kXZImMwx6Nf9K2iPplryvO1eSlkraKulAE4JezYFKGZbmHY+mkbReobVP5Rj4c00r9Iq+vOPTEJK6JT0i6fNcwxzN95K2SVrWjNg0dBgqaT3wGDAIXNLIczXADPAhsNvMRht1kswrQFI3sBHYBtyXdf45+QF4C3jfzE5mmXFmFSDpJmA7sAXozSrfgjkO7AXeNLNfssgwVQUojKk3EVr7vWnzazELvWKvmZ1KmkmigEm6AtgJDNB69/asHQXeBV4zs7/iJo5VAZKuA54ktPjuuCdrc/PAR8DLcW5PkSqg0uJfAR6NmqaDCfgAeD5Kj6gbTEl3AJ8Cl6YvW0eZBDaa2Uitg6JUwGFgbVal6jC/mdm6WgecFyETZVQYt4goFbCF0J1cPBOE2NVUtwIq97A+wgOI94b6ysAQ0Gdm39U7OO4wdC3wFPA40JOoeO1rYRi6y8wORU2U9EFsFfA0YZJtZZI82sg/wDvA62Y2Hjdx2qmILqCfzp6KGDKz2aSZZDkZdyOwg/afjBsC9hRiMm4xPh0dT5RhaFzdwF3ArcBpwrc6xxtwnkY7ARwG5oAbgLuBprwlS0TSA5IOSipXedU3LulQw14kZueIqn+dUVa4xv6s4pb2R3g58CKwFbg4YrLTwJ+V44vyW3ECGAeuAqJ+N3QK2Ac8Y2ZTSU+cdBi6AXgDuC1pHhWThItfkyKPNH4HLgQuS5GHgBHgCTP7KW7iuA9i9wOvAll/1LTQK3qJ3pOSmiZUfJzWHtUY8KyZ7Y+aIOr7gA3Ax8A1ycoVy9HK39VkF6A54Ajh7V0z3uD9ATwUpUdEmY4eAN6mMSOmmqcmtNQZ4Eriv4ErEXrVcsItptkPiWVg0Mzeq3VQlAqYB87PqlQpnASmCK25hxDYZWf9bwaYJfSalRRjyDhvZjV7cStVQCuqWwFRbivbCd3JxVMmzAbUFPVHuI8w5r02ZaE6xRjwoJn9XO/ASD+sZjZqZqsJczsHUxaunY0Bm8xsTZTgQ/IHsT5gN2HdVrNHR0VTBr4FdkQN+tnSTkVcALxEvKmIdrEwFbHTzI7lXRgk9av2ZFw7KEsaVVEm4xYjqRd4gfbqFQut/Tkzy/QLkUbcv0vA18CPtM9XFL8Cw4QHvkz5+oB4fH1Agfj6gILw9QEF4esDCsLXBxSErw8oAF8fUHS+PqBxfH1ATnx9QE58fUBOfH1ATnx9QA58fUBOir9dzWLkGzYVg3zLsuKQb9pXDDqzbeVwjoEfVqdtW7kYSdcr9IqJJgT9mEJrvznv6y4cSV2SHpb0iZLtF11NSdK+St5deV9nS5DUK2lA0meSZhMEfbaSdkDhU5lCaoknV4WX/+duX7+KsL4Lwjqzvzmzff1XhO3r55pfWuecc84555xzzjnnnHPOuf/7D+V5K4Axxp1bAAAAAElFTkSuQmCC"};
        for (NSString *k in enc) {
            NSData *data = [[NSData alloc] initWithBase64EncodedString:enc[k] options:0];
            UIImage *im = [UIImage imageWithData:data];
            if (im) d[k] = im;
        }
        cache = d;
    });
    UIImage *im = cache[name]; if (!im) return nil;
    CGFloat s = im.size.width / MAX(1.0, pt);
    return [[UIImage imageWithCGImage:im.CGImage scale:s orientation:UIImageOrientationUp]
            imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

@interface SSEAnnotation : NSObject
@property(nonatomic) SSETool tool;
@property(nonatomic,strong) UIColor *color;
@property(nonatomic) CGFloat width;      // image px（粗细）
@property(nonatomic) CGFloat param;      // 颗粒/深浅/倍数/圆角等
@property(nonatomic,strong) NSMutableArray<NSValue *> *points;
@property(nonatomic) CGRect rect;        // image coords
@property(nonatomic) CGPoint end;        // 放大镜 B 区中心
@property(nonatomic,copy) NSString *text;
- (CGRect)bounds;
@end
@implementation SSEAnnotation
- (instancetype)init { if ((self=[super init])) { _points=[NSMutableArray array]; _param=1; } return self; }
- (CGRect)bounds {
    if (self.tool==SSEToolPen || self.tool==SSEToolArrow) {
        CGRect r=CGRectNull;
        for (NSValue *v in self.points) r=CGRectUnion(r, CGRectMake(v.CGPointValue.x,v.CGPointValue.y,1,1));
        return CGRectIsNull(r)?CGRectZero:CGRectInset(r,-self.width*2,-self.width*2);
    }
    if (self.tool==SSEToolMagnifier) {
        CGFloat bw=self.rect.size.width*self.param, bh=self.rect.size.height*self.param;
        CGRect b=CGRectMake(self.end.x-bw/2,self.end.y-bh/2,bw,bh);
        return CGRectUnion(self.rect,b);
    }
    return self.rect;
}
@end

@interface SSECanvasView : UIView
@property(nonatomic,strong) UIImage *image;
@property(nonatomic,strong) NSMutableArray<SSEAnnotation *> *annotations;
@property(nonatomic,strong) SSEAnnotation *current;
@property(nonatomic,strong) SSEAnnotation *selected;
@property(nonatomic) CGRect cropRect; // image coords, empty = none
@end
@implementation SSECanvasView
- (instancetype)initWithFrame:(CGRect)f {
    if((self=[super initWithFrame:f])){ _annotations=[NSMutableArray array]; _cropRect=CGRectZero; self.backgroundColor=UIColor.whiteColor; }
    return self;
}
- (CGFloat)scaleX { return self.image ? (CGFloat)CGImageGetWidth(self.image.CGImage)/MAX(1.0,self.bounds.size.width) : 1; }
- (void)drawRect:(CGRect)r {
    [self.image drawInRect:self.bounds];
    CGFloat sx=[self scaleX];
    CGContextRef ctx=UIGraphicsGetCurrentContext();
    NSMutableArray *all=[self.annotations mutableCopy];
    if (self.current) [all addObject:self.current];
    for (SSEAnnotation *a in all) {
        CGContextSaveGState(ctx); CGContextScaleCTM(ctx,1.0/sx,1.0/sx);
        [self drawAnnotation:a ctx:ctx];
        CGContextRestoreGState(ctx);
    }
    // 选中把手（屏幕坐标，恒定大小）
    if (self.selected) {
        CGRect b=self.selected.bounds;
        CGRect sb=CGRectMake(b.origin.x/sx,b.origin.y/sx,b.size.width/sx,b.size.height/sx);
        CGContextSetStrokeColorWithColor(ctx,[UIColor colorWithRed:0.95 green:0.2 blue:0.2 alpha:1].CGColor);
        CGContextSetLineWidth(ctx,1.5);
        CGContextStrokeRect(ctx,sb);
        CGPoint corners[4]={sb.origin,CGPointMake(CGRectGetMaxX(sb),sb.origin.y),
            CGPointMake(sb.origin.x,CGRectGetMaxY(sb)),CGPointMake(CGRectGetMaxX(sb),CGRectGetMaxY(sb))};
        for (int i=0;i<4;i++) {
            CGRect h=CGRectMake(corners[i].x-5,corners[i].y-5,10,10);
            CGContextSetFillColorWithColor(ctx,UIColor.whiteColor.CGColor);
            CGContextFillEllipseInRect(ctx,h);
            CGContextStrokeEllipseInRect(ctx,h);
        }
    }
    if (!CGRectIsEmpty(self.cropRect)) {
        CGRect cb=CGRectMake(self.cropRect.origin.x/sx,self.cropRect.origin.y/sx,
                             self.cropRect.size.width/sx,self.cropRect.size.height/sx);
        CGContextSetFillColorWithColor(ctx,[UIColor colorWithWhite:0 alpha:0.45].CGColor);
        CGContextFillRect(ctx,CGRectMake(0,0,self.bounds.size.width,cb.origin.y));
        CGContextFillRect(ctx,CGRectMake(0,CGRectGetMaxY(cb),self.bounds.size.width,self.bounds.size.height-CGRectGetMaxY(cb)));
        CGContextFillRect(ctx,CGRectMake(0,cb.origin.y,cb.origin.x,cb.size.height));
        CGContextFillRect(ctx,CGRectMake(CGRectGetMaxX(cb),cb.origin.y,self.bounds.size.width-CGRectGetMaxX(cb),cb.size.height));
        CGContextSetStrokeColorWithColor(ctx,UIColor.whiteColor.CGColor);
        CGContextSetLineWidth(ctx,2); CGContextStrokeRect(ctx,cb);
    }
}
- (void)drawAnnotation:(SSEAnnotation *)a ctx:(CGContextRef)ctx {
    switch (a.tool) {
        case SSEToolPen: {
            if (a.points.count<2) return;
            CGContextSetStrokeColorWithColor(ctx,a.color.CGColor);
            CGContextSetLineWidth(ctx,a.width); CGContextSetLineCap(ctx,kCGLineCapRound); CGContextSetLineJoin(ctx,kCGLineJoinRound);
            CGContextBeginPath(ctx);
            CGPoint p0=a.points[0].CGPointValue; CGContextMoveToPoint(ctx,p0.x,p0.y);
            for (NSValue *v in a.points) CGContextAddLineToPoint(ctx,v.CGPointValue.x,v.CGPointValue.y);
            CGContextStrokePath(ctx); break; }
        case SSEToolArrow: {
            if (a.points.count<2) return;
            CGPoint s=a.points.firstObject.CGPointValue, e=a.points.lastObject.CGPointValue;
            CGContextSetStrokeColorWithColor(ctx,a.color.CGColor); CGContextSetFillColorWithColor(ctx,a.color.CGColor);
            CGContextSetLineWidth(ctx,a.width); CGContextSetLineCap(ctx,kCGLineCapRound);
            CGContextBeginPath(ctx); CGContextMoveToPoint(ctx,s.x,s.y); CGContextAddLineToPoint(ctx,e.x,e.y); CGContextStrokePath(ctx);
            CGFloat ang=atan2(e.y-s.y,e.x-s.x), head=a.width*4.5;
            CGContextBeginPath(ctx); CGContextMoveToPoint(ctx,e.x,e.y);
            CGContextAddLineToPoint(ctx,e.x-head*cos(ang-0.45),e.y-head*sin(ang-0.45));
            CGContextAddLineToPoint(ctx,e.x-head*cos(ang+0.45),e.y-head*sin(ang+0.45));
            CGContextClosePath(ctx); CGContextFillPath(ctx); break; }
        case SSEToolRect: {
            CGContextSetStrokeColorWithColor(ctx,a.color.CGColor); CGContextSetLineWidth(ctx,a.width);
            CGContextAddPath(ctx,[UIBezierPath bezierPathWithRoundedRect:a.rect cornerRadius:a.param].CGPath);
            CGContextStrokePath(ctx); break; }
        case SSEToolHighlight: {
            CGContextSetFillColorWithColor(ctx,[a.color colorWithAlphaComponent:a.param].CGColor);
            CGContextAddPath(ctx,[UIBezierPath bezierPathWithRoundedRect:a.rect cornerRadius:a.width].CGPath);
            CGContextFillPath(ctx); break; }
        case SSEToolMosaic: {
            CGRect rect=CGRectIntersection(a.rect,CGRectMake(0,0,CGImageGetWidth(self.image.CGImage),CGImageGetHeight(self.image.CGImage)));
            if (CGRectIsEmpty(rect)) return;
            CGImageRef crop=CGImageCreateWithImageInRect(self.image.CGImage,rect);
            if (!crop) return;
            CGFloat cell=MAX(6.0,a.param);
            size_t sw=MAX(1,(size_t)(rect.size.width/cell)), sh=MAX(1,(size_t)(rect.size.height/cell));
            CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
            CGContextRef small=CGBitmapContextCreate(NULL,sw,sh,8,0,cs,kCGImageAlphaPremultipliedLast);
            CGColorSpaceRelease(cs);
            if (small) {
                CGContextDrawImage(small,CGRectMake(0,0,sw,sh),crop);
                CGImageRef tiny=CGBitmapContextCreateImage(small);
                CGContextRelease(small);
                if (tiny) { CGContextSetInterpolationQuality(ctx,kCGInterpolationNone);
                    CGContextSaveGState(ctx); CGContextTranslateCTM(ctx,0,rect.origin.y*2+rect.size.height); CGContextScaleCTM(ctx,1,-1);
                    CGContextDrawImage(ctx,rect,tiny); CGContextRestoreGState(ctx); CGImageRelease(tiny); }
            }
            CGImageRelease(crop); break; }
        case SSEToolText: {
            if (!a.text.length) return;
            NSDictionary *attrs=@{NSFontAttributeName:[UIFont systemFontOfSize:a.width weight:UIFontWeightSemibold],
                                  NSForegroundColorAttributeName:a.color};
            [a.text drawInRect:a.rect withAttributes:attrs]; break; }
        case SSEToolMagnifier: {
            CGRect src=CGRectIntersection(a.rect,CGRectMake(0,0,CGImageGetWidth(self.image.CGImage),CGImageGetHeight(self.image.CGImage)));
            if (CGRectIsEmpty(src)) return;
            CGFloat bw=a.rect.size.width*a.param, bh=a.rect.size.height*a.param;
            CGRect dst=CGRectMake(a.end.x-bw/2,a.end.y-bh/2,bw,bh);
            CGImageRef crop=CGImageCreateWithImageInRect(self.image.CGImage,src);
            if (!crop) return;
            CGContextSaveGState(ctx);
            CGContextTranslateCTM(ctx,0,dst.origin.y*2+dst.size.height); CGContextScaleCTM(ctx,1,-1);
            CGContextDrawImage(ctx,dst,crop);
            CGContextRestoreGState(ctx);
            CGImageRelease(crop);
            CGContextSetStrokeColorWithColor(ctx,a.color.CGColor); CGContextSetLineWidth(ctx,MAX(2.0,a.width*0.4));
            CGContextStrokeRect(ctx,a.rect); CGContextStrokeRect(ctx,dst);
            // 连接线
            CGContextSetLineWidth(ctx,MAX(1.5,a.width*0.25));
            CGContextBeginPath(ctx);
            CGContextMoveToPoint(ctx,a.rect.origin.x,a.rect.origin.y); CGContextAddLineToPoint(ctx,dst.origin.x,dst.origin.y);
            CGContextMoveToPoint(ctx,CGRectGetMaxX(a.rect),a.rect.origin.y); CGContextAddLineToPoint(ctx,CGRectGetMaxX(dst),dst.origin.y);
            CGContextMoveToPoint(ctx,a.rect.origin.x,CGRectGetMaxY(a.rect)); CGContextAddLineToPoint(ctx,dst.origin.x,CGRectGetMaxY(dst));
            CGContextMoveToPoint(ctx,CGRectGetMaxX(a.rect),CGRectGetMaxY(a.rect)); CGContextAddLineToPoint(ctx,CGRectGetMaxX(dst),CGRectGetMaxY(dst));
            CGContextStrokePath(ctx); break; }
        default: break;
    }
}
- (UIImage *)renderedImage {
    size_t w=CGImageGetWidth(self.image.CGImage), h=CGImageGetHeight(self.image.CGImage);
    UIGraphicsImageRendererFormat *fmt=[UIGraphicsImageRendererFormat defaultFormat];
    fmt.scale=1; fmt.opaque=NO;
    UIImage *out=[[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(w,h) format:fmt]
        imageWithActions:^(UIGraphicsImageRendererContext *c){
            [self.image drawInRect:CGRectMake(0,0,w,h)];
            for (SSEAnnotation *a in self.annotations) [self drawAnnotation:a ctx:c.CGContext];
        }];
    if (!CGRectIsEmpty(self.cropRect)) {
        CGImageRef crop=CGImageCreateWithImageInRect(out.CGImage,
            CGRectIntersection(self.cropRect,CGRectMake(0,0,w,h)));
        if (crop) { out=[UIImage imageWithCGImage:crop]; CGImageRelease(crop); }
    }
    return out;
}
@end

@interface SSEditorController : UIViewController <UIScrollViewDelegate>
@property(nonatomic,strong) UIImage *image;
@property(nonatomic,copy) void (^completion)(UIImage *, NSInteger);
@end

@implementation SSEditorController {
    UIScrollView *_scroll; SSECanvasView *_canvas;
    SSETool _tool; UIColor *_color;
    CGFloat _widthPt, _grain, _depth, _radius, _magScale;
    NSMutableArray<SSEAnnotation *> *_redoStack;
    NSArray<UIView *> *_toolCells; NSArray<UIView *> *_toolTiles; NSArray<UIImageView *> *_toolIcons;
    UIView *_paramBar; UILabel *_paramLabel1, *_paramValue1, *_paramLabel2, *_paramValue2;
    UISlider *_slider1, *_slider2; UIButton *_colorDot;
    CGPoint _startImg, _lastImg; BOOL _drawing; NSInteger _dragMode; // 0 new 1 move 2 resize corner idx+2
    CGRect _dragOrigRect; CGPoint _dragOrigEnd; NSArray<NSValue *> *_dragOrigPoints;
}
- (NSArray *)toolDefs {
    return @[@[@"pen",@"涂鸦",[UIColor colorWithRed:0.98 green:0.62 blue:0.2 alpha:1]],
             @[@"arrow",@"箭头",[UIColor colorWithRed:0.92 green:0.3 blue:0.3 alpha:1]],
             @[@"mosaic",@"打码",[UIColor colorWithRed:0.62 green:0.45 blue:0.95 alpha:1]],
             @[@"rect",@"方框",[UIColor colorWithRed:0.2 green:0.55 blue:0.98 alpha:1]],
             @[@"highlight",@"高亮",[UIColor colorWithRed:0.98 green:0.75 blue:0.2 alpha:1]],
             @[@"text",@"文字",[UIColor colorWithRed:0.15 green:0.75 blue:0.65 alpha:1]],
             @[@"magnifier",@"放大镜",[UIColor colorWithRed:0.45 green:0.4 blue:0.95 alpha:1]],
             @[@"crop",@"裁切",[UIColor colorWithRed:0.3 green:0.8 blue:0.5 alpha:1]]];
}
- (void)viewDidLoad {
    [super viewDidLoad];
    _tool=SSEToolPen; _color=[UIColor colorWithRed:0.95 green:0.2 blue:0.2 alpha:1];
    _widthPt=4; _grain=48; _depth=0.55; _radius=36; _magScale=2.0;
    _redoStack=[NSMutableArray array];
    self.view.backgroundColor=[UIColor colorWithWhite:0.97 alpha:1];
    _scroll=[UIScrollView new]; _scroll.delegate=self;
    _scroll.minimumZoomScale=1; _scroll.maximumZoomScale=8;
    _scroll.showsVerticalScrollIndicator=NO; _scroll.showsHorizontalScrollIndicator=NO;
    _scroll.backgroundColor=self.view.backgroundColor;
    _scroll.panGestureRecognizer.minimumNumberOfTouches=2; // 单指画图，双指滑动
    [self.view addSubview:_scroll];
    _canvas=[[SSECanvasView alloc] initWithFrame:CGRectZero];
    _canvas.image=self.image;
    _canvas.layer.shadowColor=UIColor.blackColor.CGColor;
    _canvas.layer.shadowOpacity=0.15; _canvas.layer.shadowRadius=12; _canvas.layer.shadowOffset=CGSizeMake(0,4);
    [_scroll addSubview:_canvas];
    UIPanGestureRecognizer *draw=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drawPan:)];
    draw.minimumNumberOfTouches=1; draw.maximumNumberOfTouches=1;
    [_canvas addGestureRecognizer:draw];
    UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(canvasTap:)];
    [_canvas addGestureRecognizer:tap];
    [self buildTopBar]; [self buildParamBar]; [self buildToolBar];
    [self selectTool:0];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect b=self.view.bounds; UIEdgeInsets safe=self.view.safeAreaInsets;
    CGFloat topH=safe.top+52, toolH=86+safe.bottom, paramH=52;
    _scroll.frame=CGRectMake(0,topH,b.size.width,b.size.height-topH-toolH-paramH);
    CGFloat iw=CGImageGetWidth(self.image.CGImage), ih=CGImageGetHeight(self.image.CGImage);
    CGFloat cw=b.size.width-32, ch=cw*ih/MAX(1.0,iw);
    if (fabs(_canvas.frame.size.width-cw)>0.5) {
        _canvas.frame=CGRectMake(16,12,cw,ch);
        _scroll.contentSize=CGSizeMake(b.size.width,ch+24);
        [_canvas setNeedsDisplay];
    }
    _paramBar.frame=CGRectMake(10,b.size.height-toolH-paramH,b.size.width-20,paramH);
    [self layoutParamBar];
}
- (void)buildTopBar {
    UIButton *cancel=[UIButton buttonWithType:UIButtonTypeSystem];
    [cancel setTitle:@"✕ 取消" forState:UIControlStateNormal];
    [cancel setTitleColor:[UIColor colorWithRed:0.9 green:0.25 blue:0.25 alpha:1] forState:UIControlStateNormal];
    cancel.titleLabel.font=[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    cancel.backgroundColor=UIColor.whiteColor; cancel.layer.cornerRadius=18;
    [cancel addTarget:self action:@selector(cancelTapped) forControlEvents:UIControlEventTouchUpInside];
    UILabel *shell=[UILabel new]; shell.text=@"套壳";
    shell.font=[UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    shell.textColor=UIColor.darkGrayColor; shell.textAlignment=NSTextAlignmentCenter;
    UIButton *save=[UIButton buttonWithType:UIButtonTypeSystem];
    [save setTitle:@"保存" forState:UIControlStateNormal];
    [save setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    save.titleLabel.font=[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    save.backgroundColor=[UIColor colorWithRed:0.1 green:0.45 blue:1 alpha:1];
    save.layer.cornerRadius=18;
    [save addTarget:self action:@selector(doneTapped) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *bar=[[UIStackView alloc] initWithArrangedSubviews:@[cancel,shell,save]];
    bar.axis=UILayoutConstraintAxisHorizontal; bar.alignment=UIStackViewAlignmentCenter;
    bar.distribution=UIStackViewDistributionEqualSpacing;
    bar.translatesAutoresizingMaskIntoConstraints=NO;
    [self.view addSubview:bar];
    [cancel.widthAnchor constraintEqualToConstant:84].active=YES;
    [save.widthAnchor constraintEqualToConstant:84].active=YES;
    [cancel.heightAnchor constraintEqualToConstant:36].active=YES;
    [save.heightAnchor constraintEqualToConstant:36].active=YES;
    [NSLayoutConstraint activateConstraints:@[
        [bar.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:8],
        [bar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [bar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
        [bar.heightAnchor constraintEqualToConstant:40]]];
}
- (UILabel *)paramLabel:(NSString *)text {
    UILabel *l=[UILabel new]; l.text=text;
    l.font=[UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    l.textColor=UIColor.darkGrayColor; return l;
}
- (void)buildParamBar {
    _paramBar=[UIView new];
    _paramBar.backgroundColor=UIColor.whiteColor;
    _paramBar.layer.cornerRadius=16;
    _paramBar.layer.shadowColor=UIColor.blackColor.CGColor;
    _paramBar.layer.shadowOpacity=0.08; _paramBar.layer.shadowRadius=8; _paramBar.layer.shadowOffset=CGSizeMake(0,2);
    [self.view addSubview:_paramBar];
    _colorDot=[UIButton buttonWithType:UIButtonTypeSystem];
    _colorDot.backgroundColor=_color; _colorDot.layer.cornerRadius=13;
    _colorDot.layer.borderWidth=2; _colorDot.layer.borderColor=UIColor.whiteColor.CGColor;
    [_colorDot addTarget:self action:@selector(colorDotTapped) forControlEvents:UIControlEventTouchUpInside];
    [_paramBar addSubview:_colorDot];
    _paramLabel1=[self paramLabel:@"粗细"]; _paramValue1=[self paramLabel:@"1.0"];
    _paramLabel2=[self paramLabel:@"圆角"]; _paramValue2=[self paramLabel:@"12"];
    _slider1=[UISlider new]; _slider2=[UISlider new];
    [_slider1 addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
    [_slider2 addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
    for (UIView *v in @[_paramLabel1,_paramValue1,_paramLabel2,_paramValue2,_slider1,_slider2])
        [_paramBar addSubview:v];
}
- (void)layoutParamBar {
    CGFloat w=_paramBar.bounds.size.width;
    _colorDot.frame=CGRectMake(12,13,26,26);
    BOOL two=!_slider2.hidden;
    CGFloat x0=48, avail=w-x0-12;
    if (two) {
        CGFloat half=avail/2;
        _paramLabel1.frame=CGRectMake(x0,16,30,20);
        _slider1.frame=CGRectMake(x0+32,10,half-70,32);
        _paramValue1.frame=CGRectMake(x0+half-36,16,36,20);
        _paramLabel2.frame=CGRectMake(x0+half,16,30,20);
        _slider2.frame=CGRectMake(x0+half+32,10,half-70,32);
        _paramValue2.frame=CGRectMake(w-48,16,36,20);
    } else {
        _paramLabel1.frame=CGRectMake(x0,16,30,20);
        _slider1.frame=CGRectMake(x0+32,10,avail-80,32);
        _paramValue1.frame=CGRectMake(w-48,16,36,20);
    }
}
- (void)buildToolBar {
    UIView *bar=[UIView new]; bar.backgroundColor=UIColor.whiteColor;
    bar.translatesAutoresizingMaskIntoConstraints=NO;
    [self.view addSubview:bar];
    [NSLayoutConstraint activateConstraints:@[
        [bar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [bar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [bar.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [bar.heightAnchor constraintEqualToConstant:86]]];
    UIScrollView *rowScroll=[UIScrollView new];
    rowScroll.showsHorizontalScrollIndicator=NO;
    rowScroll.translatesAutoresizingMaskIntoConstraints=NO;
    [bar addSubview:rowScroll];
    [NSLayoutConstraint activateConstraints:@[
        [rowScroll.topAnchor constraintEqualToAnchor:bar.topAnchor constant:4],
        [rowScroll.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor],
        [rowScroll.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor],
        [rowScroll.heightAnchor constraintEqualToConstant:80]]];
    NSArray *defs=[self toolDefs];
    NSMutableArray *cells=[NSMutableArray array], *tiles=[NSMutableArray array], *icons=[NSMutableArray array];
    CGFloat cellW=58, gap=6, x=10;
    NSMutableArray *all=[defs mutableCopy];
    [all addObjectsFromArray:@[@[@"undo",@"撤销",UIColor.grayColor],
                               @[@"redo",@"重做",UIColor.grayColor],
                               @[@"copy",@"复制",[UIColor colorWithRed:0.2 green:0.55 blue:0.98 alpha:1]]]];
    for (NSArray *def in all) {
        UIColor *color=def[2];
        UIView *cell=[[UIView alloc] initWithFrame:CGRectMake(x,0,cellW,78)];
        UIView *tile=[[UIView alloc] initWithFrame:CGRectMake((cellW-46)/2,8,46,46)];
        tile.backgroundColor=[color colorWithAlphaComponent:0.16];
        tile.layer.cornerRadius=12;
        [cell addSubview:tile];
        UIImageView *iv=[[UIImageView alloc] initWithImage:SSEIcon(def[0],26)];
        iv.tintColor=color; iv.frame=CGRectMake(10,10,26,26);
        [tile addSubview:iv];
        UILabel *label=[[UILabel alloc] initWithFrame:CGRectMake(0,56,cellW,16)];
        label.text=def[1]; label.font=[UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
        label.textColor=UIColor.darkGrayColor; label.textAlignment=NSTextAlignmentCenter;
        [cell addSubview:label];
        UIButton *btn=[UIButton buttonWithType:UIButtonTypeCustom];
        btn.frame=cell.bounds; btn.tag=[cells count];
        [btn addTarget:self action:@selector(toolTapped:) forControlEvents:UIControlEventTouchUpInside];
        [cell addSubview:btn];
        [rowScroll addSubview:cell];
        [cells addObject:cell]; [tiles addObject:tile]; [icons addObject:iv];
        x+=cellW+gap;
    }
    rowScroll.contentSize=CGSizeMake(x+4,80);
    _toolCells=cells; _toolTiles=tiles; _toolIcons=icons;
}
- (void)selectTool:(NSInteger)idx {
    _tool=(SSETool)idx;
    NSArray *defs=[self toolDefs];
    for (NSInteger i=0;i<(NSInteger)defs.count;i++) {
        UIColor *c=defs[i][2];
        BOOL sel=(i==idx);
        _toolTiles[i].backgroundColor=[c colorWithAlphaComponent:sel?0.4:0.16];
        _toolTiles[i].layer.borderWidth=sel?1.5:0;
        _toolTiles[i].layer.borderColor=c.CGColor;
        // 选中放大站起
        _toolTiles[i].transform=sel?CGAffineTransformMakeScale(1.18,1.18):CGAffineTransformIdentity;
        _toolCells[i].transform=sel?CGAffineTransformMakeTranslation(0,-4):CGAffineTransformIdentity;
    }
    [self refreshParamBar];
}
- (void)refreshParamBar {
    _colorDot.hidden=(_tool==SSEToolMosaic || _tool==SSEToolCrop);
    _slider2.hidden=YES; _paramLabel2.hidden=YES; _paramValue2.hidden=YES;
    switch (_tool) {
        case SSEToolPen: case SSEToolArrow:
            _paramLabel1.text=@"粗细"; _slider1.minimumValue=1; _slider1.maximumValue=12; _slider1.value=_widthPt;
            _paramValue1.text=[NSString stringWithFormat:@"%.1f",_widthPt/4]; break;
        case SSEToolMosaic:
            _paramLabel1.text=@"颗粒"; _slider1.minimumValue=12; _slider1.maximumValue=120; _slider1.value=_grain;
            _paramValue1.text=[NSString stringWithFormat:@"%.0f",_grain/3]; break;
        case SSEToolRect:
            _paramLabel1.text=@"粗细"; _slider1.minimumValue=1; _slider1.maximumValue=12; _slider1.value=_widthPt;
            _paramValue1.text=[NSString stringWithFormat:@"%.1f",_widthPt/4];
            _slider2.hidden=NO; _paramLabel2.hidden=NO; _paramValue2.hidden=NO;
            _paramLabel2.text=@"圆角"; _slider2.minimumValue=0; _slider2.maximumValue=90; _slider2.value=_radius;
            _paramValue2.text=[NSString stringWithFormat:@"%.0f",_radius/3]; break;
        case SSEToolHighlight:
            _paramLabel1.text=@"深浅"; _slider1.minimumValue=0.1; _slider1.maximumValue=0.9; _slider1.value=_depth;
            _paramValue1.text=[NSString stringWithFormat:@"%.0f%%",_depth*100];
            _slider2.hidden=NO; _paramLabel2.hidden=NO; _paramValue2.hidden=NO;
            _paramLabel2.text=@"圆角"; _slider2.minimumValue=0; _slider2.maximumValue=90; _slider2.value=_radius;
            _paramValue2.text=[NSString stringWithFormat:@"%.0f",_radius/3]; break;
        case SSEToolText:
            _paramLabel1.text=@"字号"; _slider1.minimumValue=2; _slider1.maximumValue=16; _slider1.value=_widthPt;
            _paramValue1.text=[NSString stringWithFormat:@"%.1f",_widthPt/4]; break;
        case SSEToolMagnifier:
            _paramLabel1.text=@"A区"; _slider1.minimumValue=40; _slider1.maximumValue=400; _slider1.value=180;
            _paramValue1.text=@"90";
            _slider2.hidden=NO; _paramLabel2.hidden=NO; _paramValue2.hidden=NO;
            _paramLabel2.text=@"倍数"; _slider2.minimumValue=1.2; _slider2.maximumValue=4; _slider2.value=_magScale;
            _paramValue2.text=[NSString stringWithFormat:@"%.1f×",_magScale]; break;
        case SSEToolCrop:
            _paramLabel1.text=@"裁切"; _slider1.minimumValue=0; _slider1.maximumValue=1; _slider1.value=0;
            _paramValue1.text=@""; break;
    }
    [self layoutParamBar];
}
- (void)sliderChanged:(UISlider *)s {
    switch (_tool) {
        case SSEToolPen: case SSEToolArrow: case SSEToolRect: case SSEToolText: _widthPt=_slider1.value; break;
        case SSEToolMosaic: _grain=_slider1.value; break;
        case SSEToolHighlight: _depth=_slider1.value; _radius=_slider2.value; break;
        case SSEToolMagnifier: _magScale=_slider2.value; break;
        default: break;
    }
    if (_tool==SSEToolRect) _radius=_slider2.value;
    // 选中标注实时跟随
    SSEAnnotation *a=_canvas.selected;
    if (a && a.tool==_tool) {
        CGFloat sx=[_canvas scaleX];
        if (a.tool==SSEToolMosaic) a.param=_grain*sx/3;
        else if (a.tool==SSEToolHighlight) { a.param=_depth; a.width=_radius*sx/3; }
        else if (a.tool==SSEToolRect) { a.width=_widthPt*sx/_scroll.zoomScale; a.param=_radius*sx/3; }
        else if (a.tool==SSEToolMagnifier) a.param=_magScale;
        else a.width=_widthPt*sx/_scroll.zoomScale*(a.tool==SSEToolText?8:1);
        [_canvas setNeedsDisplay];
    }
    [self refreshParamBar];
}
- (void)colorDotTapped {
    NSArray<UIColor *> *colors=@[UIColor.redColor,UIColor.orangeColor,UIColor.yellowColor,UIColor.greenColor,
        UIColor.cyanColor,UIColor.blueColor,UIColor.purpleColor,UIColor.whiteColor,UIColor.blackColor];
    NSUInteger idx=[colors indexOfObject:_color];
    _color=colors[(idx==NSNotFound?0:idx+1)%colors.count];
    _colorDot.backgroundColor=_color;
    if (_canvas.selected) { _canvas.selected.color=_color; [_canvas setNeedsDisplay]; }
}
- (void)toolTapped:(UIButton *)b {
    if (b.tag<8) { [self selectTool:b.tag]; return; }
    if (b.tag==8) [self undoTapped];
    else if (b.tag==9) [self redoTapped];
    else if (b.tag==10) [self copyTapped];
}
- (CGPoint)imagePoint:(CGPoint)p { CGFloat sx=[_canvas scaleX]; return CGPointMake(p.x*sx,p.y*sx); }
- (SSEAnnotation *)annotationAt:(CGPoint)imgPt {
    for (SSEAnnotation *a in [_canvas.annotations reverseObjectEnumerator])
        if (CGRectContainsPoint(CGRectInset(a.bounds,-20,-20),imgPt)) return a;
    return nil;
}
- (NSInteger)cornerAt:(CGPoint)imgPt of:(SSEAnnotation *)a {
    CGRect b=a.bounds; CGFloat tol=36*[_canvas scaleX]/_scroll.zoomScale;
    CGPoint corners[4]={b.origin,CGPointMake(CGRectGetMaxX(b),b.origin.y),
        CGPointMake(b.origin.x,CGRectGetMaxY(b)),CGPointMake(CGRectGetMaxX(b),CGRectGetMaxY(b))};
    for (int i=0;i<4;i++) if (hypot(imgPt.x-corners[i].x,imgPt.y-corners[i].y)<tol) return i;
    return -1;
}
- (void)drawPan:(UIPanGestureRecognizer *)g {
    CGPoint p=[self imagePoint:[g locationInView:_canvas]];
    CGFloat sx=[_canvas scaleX];
    if (g.state==UIGestureRecognizerStateBegan) {
        _startImg=p; _lastImg=p; _drawing=YES; _dragMode=0;
        // 先看选中标注把手/主体
        SSEAnnotation *sel=_canvas.selected;
        if (sel) {
            NSInteger corner=[self cornerAt:p of:sel];
            if (corner>=0) { _dragMode=2+corner; _dragOrigRect=sel.rect; _dragOrigEnd=sel.end; _dragOrigPoints=[sel.points copy]; return; }
            if (CGRectContainsPoint(CGRectInset(sel.bounds,-16,-16),p)) {
                _dragMode=1; _dragOrigRect=sel.rect; _dragOrigEnd=sel.end; _dragOrigPoints=[sel.points copy]; return;
            }
        }
        if (_tool==SSEToolText) { _drawing=NO; return; }
        SSEAnnotation *a=[SSEAnnotation new];
        a.tool=_tool; a.color=_color;
        a.width=_widthPt*sx/_scroll.zoomScale;
        if (_tool==SSEToolMosaic) a.param=_grain*sx/3;
        else if (_tool==SSEToolHighlight) { a.param=_depth; a.width=_radius*sx/3; }
        else if (_tool==SSEToolRect) a.param=_radius*sx/3;
        else if (_tool==SSEToolMagnifier) { a.param=_magScale; a.end=CGPointMake(p.x+220*sx/3,p.y-160*sx/3); }
        [a.points addObject:[NSValue valueWithCGPoint:p]];
        a.rect=CGRectMake(p.x,p.y,0,0);
        _canvas.current=a;
        _canvas.selected=nil;
    } else if (_drawing && (g.state==UIGestureRecognizerStateChanged || g.state==UIGestureRecognizerStateEnded)) {
        CGFloat dx=p.x-_startImg.x, dy=p.y-_startImg.y;
        if (_dragMode==1 && _canvas.selected) {
            SSEAnnotation *a=_canvas.selected;
            a.rect=CGRectOffset(_dragOrigRect,dx,dy);
            a.end=CGPointMake(_dragOrigEnd.x+dx,_dragOrigEnd.y+dy);
            NSMutableArray *pts=[NSMutableArray array];
            for (NSValue *v in _dragOrigPoints)
                [pts addObject:[NSValue valueWithCGPoint:CGPointMake(v.CGPointValue.x+dx,v.CGPointValue.y+dy)]];
            a.points=pts;
        } else if (_dragMode>=2 && _canvas.selected) {
            SSEAnnotation *a=_canvas.selected;
            CGRect r=_dragOrigRect;
            NSInteger c=_dragMode-2;
            CGFloat x1=r.origin.x, y1=r.origin.y, x2=CGRectGetMaxX(r), y2=CGRectGetMaxY(r);
            if (c==0){x1+=dx;y1+=dy;} else if (c==1){x2+=dx;y1+=dy;}
            else if (c==2){x1+=dx;y2+=dy;} else {x2+=dx;y2+=dy;}
            a.rect=CGRectMake(MIN(x1,x2),MIN(y1,y2),fabs(x2-x1),fabs(y2-y1));
            if (a.tool==SSEToolText && a.text.length) {
                // 文字缩放字号
                a.width=MAX(12.0,a.rect.size.height*0.8);
            }
        } else if (_canvas.current) {
            SSEAnnotation *a=_canvas.current;
            [a.points addObject:[NSValue valueWithCGPoint:p]];
            a.rect=CGRectMake(MIN(_startImg.x,p.x),MIN(_startImg.y,p.y),fabs(dx),fabs(dy));
            if (_tool==SSEToolCrop) _canvas.cropRect=a.rect;
        }
        if (g.state==UIGestureRecognizerStateEnded) {
            if (_dragMode==0 && _canvas.current) {
                SSEAnnotation *a=_canvas.current;
                if (_tool==SSEToolCrop) {
                    if (a.rect.size.width<20 || a.rect.size.height<20) _canvas.cropRect=CGRectZero;
                } else if (a.tool==SSEToolPen || a.tool==SSEToolArrow ||
                           (a.rect.size.width>8 && a.rect.size.height>8)) {
                    [_canvas.annotations addObject:a];
                    [_redoStack removeAllObjects];
                    _canvas.selected=a;
                }
                _canvas.current=nil;
            }
            _drawing=NO; _dragMode=0;
        }
        [_canvas setNeedsDisplay];
    } else if (g.state==UIGestureRecognizerStateCancelled || g.state==UIGestureRecognizerStateFailed) {
        _canvas.current=nil; _drawing=NO; _dragMode=0; [_canvas setNeedsDisplay];
    }
    _lastImg=p;
}
- (void)canvasTap:(UITapGestureRecognizer *)g {
    CGPoint p=[self imagePoint:[g locationInView:_canvas]];
    if (_tool==SSEToolText) {
        SSEAnnotation *hit=[self annotationAt:p];
        if (hit && hit.tool==SSEToolText) { _canvas.selected=hit; [_canvas setNeedsDisplay]; return; }
        UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"添加文字" message:nil preferredStyle:UIAlertControllerStyleAlert];
        [alert addTextFieldWithConfigurationHandler:^(UITextField *tf){ tf.placeholder=@"输入文字"; }];
        __weak typeof(self) weak=self;
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *act){
            __strong typeof(weak) strong=weak; if(!strong) return;
            NSString *text=alert.textFields.firstObject.text;
            if (!text.length) return;
            SSEAnnotation *a=[SSEAnnotation new];
            a.tool=SSEToolText; a.color=strong->_color; a.text=text;
            CGFloat sx=[strong->_canvas scaleX];
            a.width=strong->_widthPt*8*sx/strong->_scroll.zoomScale;
            CGSize size=[text sizeWithAttributes:@{NSFontAttributeName:[UIFont systemFontOfSize:a.width weight:UIFontWeightSemibold]}];
            a.rect=CGRectMake(p.x,p.y,size.width+10,size.height+10);
            [strong->_canvas.annotations addObject:a];
            [strong->_redoStack removeAllObjects];
            strong->_canvas.selected=a;
            [strong->_canvas setNeedsDisplay];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    _canvas.selected=[self annotationAt:p];
    [_canvas setNeedsDisplay];
}
- (UIView *)viewForZoomingInScrollView:(UIScrollView *)sv { return _canvas; }
- (void)undoTapped {
    if (_canvas.annotations.count) {
        [_redoStack addObject:_canvas.annotations.lastObject];
        [_canvas.annotations removeLastObject];
        _canvas.selected=nil;
    } else if (!CGRectIsEmpty(_canvas.cropRect)) _canvas.cropRect=CGRectZero;
    [_canvas setNeedsDisplay];
}
- (void)redoTapped {
    if (_redoStack.count) {
        [_canvas.annotations addObject:_redoStack.lastObject];
        [_redoStack removeLastObject];
    }
    [_canvas setNeedsDisplay];
}
- (void)cancelTapped { if (self.completion) self.completion(nil,0); }
- (void)doneTapped {
    UIImage *out=(_canvas.annotations.count||!CGRectIsEmpty(_canvas.cropRect))?[_canvas renderedImage]:self.image;
    if (self.completion) self.completion(out,1);
}
- (void)copyTapped {
    UIImage *out=(_canvas.annotations.count||!CGRectIsEmpty(_canvas.cropRect))?[_canvas renderedImage]:self.image;
    if (self.completion) self.completion(out,2);
}
@end

static UIWindow *gSSEWindow=nil;
void SSShowLongEditor(UIImage *image, UIWindowScene *scene, void (^completion)(UIImage *, NSInteger)) {
    if (!image) { if (completion) completion(nil,0); return; }
    SSEditorController *vc=[SSEditorController new];
    vc.image=image;
    __block void (^done)(UIImage *, NSInteger)=completion;
    vc.completion=^(UIImage *edited, NSInteger action){
        UIWindow *w=gSSEWindow; gSSEWindow=nil;
        if (w) { w.hidden=YES; w.rootViewController=nil; }
        if (done) done(edited,action);
    };
    UIWindow *window=scene?[[UIWindow alloc] initWithWindowScene:scene]
                          :[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    window.frame=scene?scene.coordinateSpace.bounds:UIScreen.mainScreen.bounds;
    window.windowLevel=UIWindowLevelAlert+1000;
    window.rootViewController=vc;
    window.hidden=NO;
    [window makeKeyAndVisible];
    gSSEWindow=window;
}
